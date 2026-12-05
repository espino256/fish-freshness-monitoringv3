import 'dart:typed_data';
import 'dart:math' as math;

import 'package:image/image.dart' as img;

import '../models/visual_inspection.dart';
import '../models/image_region.dart';
import 'image_region_analysis_service.dart';
import 'ai/gills_image_contract.dart';
import 'ai/gills_image_native.dart'
    if (dart.library.js_interop) 'ai/gills_image_web.dart'
    as gills_pixels;

/// Validates a user-selected fish region without claiming object detection.
///
/// This synchronous service only prepares images. Experimental inference lives
/// in AiInferenceService. These checks are not freshness or part detection.
class VisualInspectionService {
  const VisualInspectionService();

  /// Uses the selected model's orientation policy for both preview and input.
  /// Gills V3's original notebook decodes stored pixels without EXIF transpose.
  static String orientationPolicyFor(FishPart part) => part == FishPart.gills
      ? 'Original Gills V3 notebook: no EXIF transpose; explicit user quarter-turns only.'
      : 'Bake EXIF orientation, then user quarter-turns.';

  /// No model invocation or freshness inference is performed by the preview.
  static InspectionImagePreview preview(VisualInspectionRequest request) {
    final decoded = _decode(request);
    final image = decoded.image;
    return InspectionImagePreview(
      image == null ? null : img.encodePng(image),
      decoded.width,
      decoded.height,
      decoded.reason,
    );
  }

  static VisualInspectionResult inspect(VisualInspectionRequest request) =>
      _inspect(request);

  /// CPU work and local FFI only, without platform channels or asset calls;
  /// safe to call via compute on native platforms.
  static PreparedVisualInspection prepare(VisualInspectionRequest request) {
    Float32List? input;
    final inspection = _inspect(
      request,
      onUsableImage: (image) {
        input = prepareRgbInput(
          request.part == FishPart.gills ? image : downscaleForV8(image),
        );
      },
    );
    return PreparedVisualInspection(inspection, input);
  }

  /// AquaSense V8 (eyes, scales) was trained on photos first reduced to
  /// 320x320 with an area-averaging (antialiased) resize, then bilinear 224.
  /// Matching that first step avoids aliasing from very large phone photos.
  static img.Image downscaleForV8(img.Image image) =>
      image.width > 320 || image.height > 320
      ? img.copyResize(
          image,
          width: 320,
          height: 320,
          interpolation: img.Interpolation.average,
        )
      : image;

  /// TensorFlow's default half-pixel bilinear resize, retaining float pixels.
  /// Gills V3's manifest requires RGB float32 bilinear input, with no division.
  /// Decoder/coordinate equivalence to training remains a reference-fixture gate.
  /// The graph already rescales; supply RGB float32 in the 0–255 range.
  static Float32List prepareRgbInput(img.Image image) {
    final verified = gills_pixels.resizeRgb(image);
    if (verified != null) return verified;
    // Browser preview/test helper: retain TF float32 arithmetic too. Browser
    // model invocation stays disabled; it does not silently use this decoder.
    final scalar = Float32List(1);
    double f32(double value) {
      scalar[0] = value;
      return scalar[0];
    }

    final scaleX = f32(image.width / 224);
    final scaleY = f32(image.height / 224);
    final input = Float32List(224 * 224 * 3);
    var index = 0;
    for (var y = 0; y < 224; y++) {
      final sourceY = f32(f32((y + 0.5) * scaleY) - 0.5);
      final floorY = sourceY.floor();
      final y0 = math.max(0, floorY);
      final y1 = math.min(floorY + 1, image.height - 1);
      final dy = f32(sourceY - floorY);
      for (var x = 0; x < 224; x++) {
        final sourceX = f32(f32((x + 0.5) * scaleX) - 0.5);
        final floorX = sourceX.floor();
        final x0 = math.max(0, floorX);
        final x1 = math.min(floorX + 1, image.width - 1);
        final dx = f32(sourceX - floorX);
        final a = image.getPixel(x0, y0);
        final b = image.getPixel(x1, y0);
        final c = image.getPixel(x0, y1);
        final d = image.getPixel(x1, y1);
        double interpolate(num aa, num bb, num cc, num dd) {
          final aaa = (aa * 255).roundToDouble();
          final bbb = (bb * 255).roundToDouble();
          final ccc = (cc * 255).roundToDouble();
          final ddd = (dd * 255).roundToDouble();
          final top = f32(aaa + f32((bbb - aaa) * dx));
          final bottom = f32(ccc + f32((ddd - ccc) * dx));
          return f32(top + f32(f32(bottom - top) * dy));
        }

        input[index++] = interpolate(
          a.rNormalized,
          b.rNormalized,
          c.rNormalized,
          d.rNormalized,
        );
        input[index++] = interpolate(
          a.gNormalized,
          b.gNormalized,
          c.gNormalized,
          d.gNormalized,
        );
        input[index++] = interpolate(
          a.bNormalized,
          b.bNormalized,
          c.bNormalized,
          d.bNormalized,
        );
      }
    }
    return input;
  }

  static VisualInspectionResult _inspect(
    VisualInspectionRequest request, {
    void Function(img.Image)? onUsableImage,
  }) {
    final decoded = _decode(request);
    final image = decoded.image;
    if (image == null) {
      return _inconclusive(
        request.part,
        decoded.width,
        decoded.height,
        decoded.reason!,
      );
    }

    var sum = 0.0;
    var squaredSum = 0.0;
    var count = 0;
    final step = image.width * image.height > 500000 ? 4 : 2;
    for (var y = 0; y < image.height; y += step) {
      for (var x = 0; x < image.width; x += step) {
        final p = image.getPixel(x, y);
        final luminance =
            0.2126 * p.rNormalized +
            0.7152 * p.gNormalized +
            0.0722 * p.bNormalized;
        sum += luminance;
        squaredSum += luminance * luminance;
        count++;
      }
    }
    final mean = sum / count;
    final variance = squaredSum / count - mean * mean;
    if (mean < 0.08) {
      return _inconclusive(
        request.part,
        image.width,
        image.height,
        'The image is too dark. Use even lighting and retake the selected fish part.',
      );
    }
    if (mean > 0.96) {
      return _inconclusive(
        request.part,
        image.width,
        image.height,
        'The image is overexposed. Reduce glare and retake the selected fish part.',
      );
    }
    if (variance < 0.002) {
      return _inconclusive(
        request.part,
        image.width,
        image.height,
        'The image has too little detail and may be blurred or unfocused. Retake it closer to the selected fish part.',
      );
    }
    onUsableImage?.call(image);
    final measurements = request.region == null
        ? const ImageRegionMeasurements(
            reason:
                'Select and apply a fish-part ROI to calculate image descriptors.',
          )
        : ImageRegionAnalysisService.analyze(
            image,
            request.region!,
            selectionMask: request.selectionMask,
          );
    return VisualInspectionResult(
      part: request.part,
      width: image.width,
      height: image.height,
      isImageUsable: true,
      measurements: measurements,
      reason:
          'Basic image checks passed. These checks do not verify fish anatomy or specimen freshness. '
          'Experimental model results and official assessment are reported separately.',
    );
  }

  static _DecodedImage _decode(VisualInspectionRequest request) {
    if (request.bytes.length > 10 * 1024 * 1024) {
      return const _DecodedImage(
        null,
        0,
        0,
        'Image exceeds 10 MiB. Choose a smaller JPEG or PNG.',
      );
    }
    img.Image? image;
    try {
      final decoder = img.findDecoderForData(request.bytes);
      if (decoder is! img.JpegDecoder && decoder is! img.PngDecoder) {
        return const _DecodedImage(
          null,
          0,
          0,
          'Choose a valid JPEG or PNG image.',
        );
      }
      final info = decoder!.startDecode(request.bytes);
      if (info != null) {
        // Inspect dimensions before allocating the decoded pixel buffer.
        if (info.width < 100 ||
            info.height < 100 ||
            info.width * info.height > 16000000) {
          return _DecodedImage(
            null,
            info.width,
            info.height,
            'Use an image from 100 × 100 pixels up to 16 megapixels.',
          );
        }
        if (info.numFrames > 1) {
          return _DecodedImage(
            null,
            info.width,
            info.height,
            'Choose a single still JPEG or PNG image.',
          );
        }
        image = request.part == FishPart.gills && decoder is img.JpegDecoder
            ? gills_pixels.decodeJpeg(request.bytes)
            : decoder.decodeFrame(0);
      }
      if (image != null) {
        if (request.part == FishPart.gills) {
          // Match STEP 46B's tf.io.decode_image: retain stored pixel orientation.
          // Clear the in-memory tag so PNG preview renderers cannot transpose it.
          // Encoded source bytes are preserved, and no model normalization changes.
          image.exif.imageIfd.orientation = 1;
          if (image.format == img.Format.uint16) {
            // TF decode_image defaults to uint8: retain the high byte of PNG16.
            final rgb8 = img.Image(width: image.width, height: image.height);
            for (final pixel in image) {
              rgb8.setPixelRgb(
                pixel.x,
                pixel.y,
                pixel.r.toInt() >> 8,
                pixel.g.toInt() >> 8,
                pixel.b.toInt() >> 8,
              );
            }
            image = rgb8;
          }
        } else {
          image = img.bakeOrientation(image);
        }
      }
      if (image != null && request.quarterTurns % 4 != 0) {
        image = img.copyRotate(image, angle: (request.quarterTurns % 4) * 90);
      }
    } on GillsPreprocessingUnavailable {
      rethrow;
    } on Object {
      image = null;
    }
    if (image == null) {
      return const _DecodedImage(
        null,
        0,
        0,
        'The image cannot be decoded. Choose a valid JPEG or PNG.',
      );
    }
    return _DecodedImage(image, image.width, image.height, null);
  }

  static VisualInspectionResult _inconclusive(
    FishPart part,
    int width,
    int height,
    String reason, {
    bool usable = false,
  }) => VisualInspectionResult(
    part: part,
    width: width,
    height: height,
    isImageUsable: usable,
    reason: reason,
  );
}

class VisualInspectionRequest {
  const VisualInspectionRequest(
    this.bytes,
    this.part, {
    this.region,
    this.quarterTurns = 0,
    this.selectionMask,
  });
  final Uint8List bytes;
  final FishPart part;
  final ImageRegion? region;
  final int quarterTurns;
  final Uint8List? selectionMask;
}

class InspectionImagePreview {
  const InspectionImagePreview(
    this.bytes,
    this.width,
    this.height,
    this.reason,
  );
  final Uint8List? bytes;
  final int width, height;
  final String? reason;
}

class _DecodedImage {
  const _DecodedImage(this.image, this.width, this.height, this.reason);
  final img.Image? image;
  final int width, height;
  final String? reason;
}

class PreparedVisualInspection {
  const PreparedVisualInspection(this.inspection, this.input);
  final VisualInspectionResult inspection;
  final Float32List? input;
}
