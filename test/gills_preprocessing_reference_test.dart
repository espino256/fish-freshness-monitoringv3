@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:aqua_sense/models/visual_inspection.dart';
import 'package:aqua_sense/services/visual_inspection_service.dart';
import 'package:aqua_sense/services/ai/gills_image_native.dart' as native;
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const directory = 'docs/ai_integration/fixtures/gills_preprocessing_v3_tf221';
  final reference =
      jsonDecode(File('$directory/reference.json').readAsStringSync()) as Map;
  for (final raw in reference['samples'] as List) {
    final sample = raw as Map;
    test(
      '${sample['image']} matches the independently measured original TensorFlow tensor byte for byte',
      () async {
        expect(reference['scientific_validation'], false);
        expect(reference['model_execution'], false);
        final bytes = await File('$directory/${sample['image']}').readAsBytes();
        expect(sha256.convert(bytes).toString(), sample['image_sha256']);
        final prepared = VisualInspectionService.prepare(
          VisualInspectionRequest(bytes, FishPart.gills),
        );
        expect(
          prepared.inspection.isImageUsable,
          true,
          reason: prepared.inspection.reason,
        );
        expect(prepared.input, isNotNull);
        expect(
          sha256.convert(prepared.input!.buffer.asUint8List()).toString(),
          sample['tensor_sha256'],
        );
        expect(prepared.inspection.experimentalAi, isNull);
      },
    );
  }
  test(
    'native JPEG decode rejects corrupt, truncated and oversized inputs without returning pixels',
    () async {
      expect(
        () => native.decodeJpeg(Uint8List.fromList([0xff, 0xd8, 0, 0])),
        throwsFormatException,
      );
      final valid = await File('$directory/rgb.jpg').readAsBytes();
      expect(
        () => native.decodeJpeg(
          Uint8List.sublistView(valid, 0, valid.length ~/ 2),
        ),
        throwsFormatException,
      );
      expect(
        () => native.decodeJpeg(Uint8List(10 * 1024 * 1024 + 1)),
        throwsFormatException,
      );
    },
  );
}
