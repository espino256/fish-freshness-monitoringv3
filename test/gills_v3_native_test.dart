@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:aqua_sense/models/experimental_ai.dart';
import 'package:aqua_sense/models/visual_inspection.dart';
import 'package:aqua_sense/services/ai/ai_runtime_native.dart';
import 'package:aqua_sense/services/ai_inference_service.dart';
import 'package:aqua_sense/services/visual_inspection_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('real native Gills V3 agrees with C API synthetic reference', () async {
    final fixture =
        jsonDecode(
              await File(
                'docs/ai_integration/fixtures/gills_v3_synthetic_reference.json',
              ).readAsString(),
            )
            as Map<String, dynamic>;
    expect(fixture['fixture_type'], 'synthetic_software_reference');
    expect(fixture['scientific_validation'], isFalse);
    expect(fixture['model_sha256'], ExperimentalFishModel.gills.sha256);
    final image = img.Image(width: 224, height: 224);
    for (var y = 0; y < 224; y++) {
      for (var x = 0; x < 224; x++) {
        image.setPixelRgb(x, y, x % 256, (x + y) % 256, y % 256);
      }
    }
    final input = VisualInspectionService.prepareRgbInput(image);
    expect(
      sha256.convert(input.buffer.asUint8List()).toString(),
      fixture['input_float32_sha256'],
    );
    final runtime = await createAiRuntime(ExperimentalFishModel.gills);
    final service = AiInferenceService();
    try {
      final direct = await runtime.run(input);
      expect(direct.evidence['interpreterInitialized'], isTrue);
      expect(direct.evidence['inferenceExecuted'], isTrue);
      expect(direct.evidence['interpreterClosed'], isTrue);
      expect(
        direct.evidence['loadedModelSha256'],
        ExperimentalFishModel.gills.sha256,
      );
      expect(direct.evidence['actualInputTensorShape'], [1, 224, 224, 3]);
      expect(direct.evidence['actualOutputTensorShape'], [1, 3]);
      expect(
        '${direct.evidence['actualInputTensorType']}',
        contains('float32'),
      );
      final inspection = await service.analyze(
        VisualInspectionRequest(img.encodePng(image), FishPart.gills),
      );
      final result = inspection.experimentalAi!;
      expect(
        result.status,
        ExperimentalAiStatus.completed,
        reason: result.message,
      );
      expect(inspection.outcome, VisualFreshness.inconclusive);
      expect(
        result.experimentalPrediction,
        'Spoiled',
        reason: 'Synthetic input only; no physical fish claim.',
      );
      final expected = (fixture['scores'] as List).cast<num>();
      var maximum = 0.0;
      for (var i = 0; i < 3; i++) {
        maximum = math.max(maximum, (expected[i] - result.scores[i]).abs());
        expect(result.scores[i], closeTo(expected[i], 1e-4));
        expect(direct.scores[i], closeTo(result.scores[i], 1e-5));
      }
      final record = {
        'comparison':
            'Flutter native versus C API on identical synthetic RGB tensor',
        'modelSha256': ExperimentalFishModel.gills.sha256,
        'runtime': result.runtime,
        'referenceScores': expected,
        'flutterScores': result.scores,
        'maximumAbsoluteDifference': maximum,
        'absoluteTolerance': 1e-4,
        'scientificValidation': false,
        'upstreamFishReferenceParity': false,
      };
      final directory = Directory('build/ai-integration')
        ..createSync(recursive: true);
      await File(
        '${directory.path}/gills-v3-flutter-synthetic-comparison.json',
      ).writeAsString(jsonEncode(record));
      debugPrint(jsonEncode(record));
    } finally {
      await runtime.dispose();
      await service.dispose();
    }
  });
}
