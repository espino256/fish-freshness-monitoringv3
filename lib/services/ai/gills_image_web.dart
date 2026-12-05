import 'dart:typed_data';
import 'package:image/image.dart' as img;

// Browser preview only. Active browser classification remains disabled.
img.Image? decodeJpeg(Uint8List bytes) {
  final exif = img.decodeJpgExif(bytes);
  if (exif != null) {
    exif.imageIfd.orientation = null;
    bytes = img.injectJpgExif(bytes, exif) ?? bytes;
  }
  return img.decodeJpg(bytes);
}

Float32List? resizeRgb(img.Image image) => null;
