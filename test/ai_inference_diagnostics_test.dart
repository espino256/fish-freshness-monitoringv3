import 'dart:convert';

import 'package:aqua_sense/models/experimental_ai.dart';
import 'package:aqua_sense/widgets/ai_inference_diagnostics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'actual execution evidence and all scores remain separate from official result',
    (tester) async {
      final result = ExperimentalAiResult(
        model: ExperimentalFishModel.gills,
        status: ExperimentalAiStatus.completed,
        message: 'Software UI fixture only',
        classMappingVerified: true,
        scores: [.9, .05, .05],
        diagnostics: {
          'interpreterInitialized': true,
          'inferenceExecuted': true,
          'actualInputTensorShape': [1, 224, 224, 3],
          'observedInputPixelRange': [0.0, 255.0],
          'interpreterClosed': true,
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AiInferenceDiagnostics(
                result: result,
                imageSource: 'camera',
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Inference diagnostics'));
      await tester.pumpAndSettle();
      final text = tester
          .widget<SelectableText>(find.byKey(const Key('ai-diagnostics-json')))
          .data!;
      final report = jsonDecode(text) as Map<String, dynamic>;
      expect(report['outputScores'], {
        'Fresh': .9,
        'Moderate': .05,
        'Spoiled': .05,
      });
      expect(report['thresholdDecision'], 'Fresh');
      expect(report['inferenceExecuted'], true);
      expect(report['officialResult'], 'Inconclusive');
      expect(report['officialClassificationEnabled'], false);
      expect(report['imageSource'], 'camera');
      expect(text, isNot(contains('Bearer')));
    },
  );

  test(
    'low score explains abstention without erasing the raw leading class',
    () {
      final result = ExperimentalAiResult(
        model: ExperimentalFishModel.gills,
        status: ExperimentalAiStatus.completed,
        message: 'Below the experimental threshold of 0.85.',
        classMappingVerified: true,
        scores: [.6, .3, .1],
      );
      final report = result.diagnosticReport('gallery');
      expect(report['highestScoringClass'], 'Fresh');
      expect(report['thresholdDecision'], 'Inconclusive');
      expect(report['maximumSoftmaxScore'], .6);
      expect(report['inconclusiveReason'], contains('0.85'));
      expect(report['outputScores'], {
        'Fresh': .6,
        'Moderate': .3,
        'Spoiled': .1,
      });
    },
  );

  test(
    'image rejection does not pretend the interpreter ran or invent scores',
    () {
      final result = ExperimentalAiResult(
        model: ExperimentalFishModel.gills,
        status: ExperimentalAiStatus.qualityRejected,
        message: 'Image is too dark.',
        diagnostics: {
          'interpreterInitialized': false,
          'inferenceExecuted': false,
        },
      );
      final report = result.diagnosticReport('esp32cam');
      expect(report['inferenceExecuted'], false);
      expect(report['outputScores'], null);
      expect(report['inconclusiveReason'], 'Image is too dark.');
    },
  );
}
