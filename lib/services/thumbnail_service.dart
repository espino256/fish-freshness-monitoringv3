import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Creates the small JPEG previews stored with inspection records.
abstract final class ThumbnailService {
  static const maxEdge = 144;

  /// Returns a JPEG no larger than [maxEdge] pixels, or null when the bytes
  /// cannot be decoded. Runs off the UI isolate.
  static Future<Uint8List?> create(Uint8List bytes) async {
    try {
      return await compute(_build, bytes);
    } on Object {
      return null;
    }
  }
}

Uint8List? _build(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final oriented = img.bakeOrientation(decoded);
  final landscape = oriented.width >= oriented.height;
  final resized = img.copyResize(
    oriented,
    width: landscape ? ThumbnailService.maxEdge : null,
    height: landscape ? null : ThumbnailService.maxEdge,
  );
  return Uint8List.fromList(img.encodeJpg(resized, quality: 62));
}
