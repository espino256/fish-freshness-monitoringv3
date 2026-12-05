import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;

import 'gills_image_contract.dart';

DynamicLibrary? _library;
DynamicLibrary get _imageLibrary {
  try {
    return _library ??= DynamicLibrary.open(
      Platform.environment['AQUASENSE_IMAGE_LIB_PATH'] ??
          (Platform.isWindows
              ? 'aquasense_image.dll'
              : 'libaquasense_image.so'),
    );
  } on Object {
    throw const GillsPreprocessingUnavailable();
  }
}

typedef _Decode =
    Int32 Function(
      Pointer<Uint8>,
      UintPtr,
      Pointer<Pointer<Uint8>>,
      Pointer<Int32>,
      Pointer<Int32>,
    );
typedef _DecodeDart =
    int Function(
      Pointer<Uint8>,
      int,
      Pointer<Pointer<Uint8>>,
      Pointer<Int32>,
      Pointer<Int32>,
    );
typedef _Release = Void Function(Pointer<Void>);
typedef _ReleaseDart = void Function(Pointer<Void>);
typedef _Resize =
    Int32 Function(
      Pointer<Uint8>,
      UintPtr,
      Int32,
      Int32,
      Pointer<Float>,
      UintPtr,
    );
typedef _ResizeDart =
    int Function(Pointer<Uint8>, int, int, int, Pointer<Float>, int);

img.Image decodeJpeg(Uint8List bytes) {
  final library = _imageLibrary;
  final decode = library.lookupFunction<_Decode, _DecodeDart>(
    'aquasense_decode_jpeg',
  );
  final release = library.lookupFunction<_Release, _ReleaseDart>(
    'aquasense_image_free',
  );
  final encoded = calloc<Uint8>(bytes.length);
  final output = calloc<Pointer<Uint8>>();
  final width = calloc<Int32>();
  final height = calloc<Int32>();
  try {
    encoded.asTypedList(bytes.length).setAll(0, bytes);
    final status = decode(encoded, bytes.length, output, width, height);
    if (status != 0 || output.value == nullptr) {
      throw const FormatException(
        'JPEG is malformed or unsupported by the verified decoder.',
      );
    }
    final w = width.value, h = height.value;
    if (w < 100 || h < 100 || w * h > 16000000) {
      throw const FormatException(
        'JPEG dimensions exceed the verified image limits.',
      );
    }
    final rgb = Uint8List.fromList(output.value.asTypedList(w * h * 3));
    return img.Image.fromBytes(
      width: w,
      height: h,
      bytes: rgb.buffer,
      numChannels: 3,
      order: img.ChannelOrder.rgb,
    );
  } finally {
    if (output.value != nullptr) release(output.value.cast<Void>());
    calloc.free(height);
    calloc.free(width);
    calloc.free(output);
    calloc.free(encoded);
  }
}

Float32List? resizeRgb(img.Image image) {
  final resize = _imageLibrary.lookupFunction<_Resize, _ResizeDart>(
    'aquasense_resize_rgb',
  );
  final length = image.width * image.height * 3;
  const count = 224 * 224 * 3;
  final rgb = calloc<Uint8>(length);
  final output = calloc<Float>(count);
  try {
    final pixels = rgb.asTypedList(length);
    var i = 0;
    for (final pixel in image) {
      pixels[i++] = (pixel.rNormalized * 255).round().clamp(0, 255);
      pixels[i++] = (pixel.gNormalized * 255).round().clamp(0, 255);
      pixels[i++] = (pixel.bNormalized * 255).round().clamp(0, 255);
    }
    if (resize(rgb, length, image.width, image.height, output, count) != 0) {
      throw const FormatException('Invalid RGB image dimensions.');
    }
    return Float32List.fromList(output.asTypedList(count));
  } finally {
    calloc.free(output);
    calloc.free(rgb);
  }
}
