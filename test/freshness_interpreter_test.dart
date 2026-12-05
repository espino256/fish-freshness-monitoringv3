import 'package:aqua_sense/models/visual_inspection.dart';
import 'package:aqua_sense/models/experimental_ai.dart';
import 'package:aqua_sense/services/freshness_interpreter.dart';
import 'package:flutter_test/flutter_test.dart';

const _map = [
  VisualFreshness.fresh,
  VisualFreshness.moderate,
  VisualFreshness.spoiled,
];

void main() {
  test('highest class above the minimum confidence becomes the result', () {
    final v = interpretScores(
      [0.924, 0.05, 0.026],
      classMap: _map,
      minConfidence: 0.6,
    );
    expect(v.result, VisualFreshness.fresh);
    expect(v.confidence, closeTo(0.924, 1e-9));
    expect(v.reason, isNull);
  });

  test(
    'confident Moderate and Spoiled predictions keep their mapped labels',
    () {
      expect(
        interpretScores([.1, .8, .1], classMap: _map, minConfidence: .6).result,
        VisualFreshness.moderate,
      );
      expect(
        interpretScores([.1, .1, .8], classMap: _map, minConfidence: .6).result,
        VisualFreshness.spoiled,
      );
    },
  );

  test('class map controls which label an output index means', () {
    final v = interpretScores(
      [0.1, 0.1, 0.8],
      classMap: const [
        VisualFreshness.spoiled,
        VisualFreshness.moderate,
        VisualFreshness.fresh,
      ],
      minConfidence: 0.6,
    );
    expect(v.result, VisualFreshness.fresh);
  });

  test('low confidence is inconclusive but keeps the confidence value', () {
    final v = interpretScores(
      [0.4, 0.35, 0.25],
      classMap: _map,
      minConfidence: 0.6,
    );
    expect(v.result, VisualFreshness.inconclusive);
    expect(v.confidence, closeTo(0.4, 1e-9));
    expect(v.reason, isNotNull);
  });

  test('ties and malformed scores never produce a label', () {
    expect(
      interpretScores(
        [0.45, 0.45, 0.1],
        classMap: _map,
        minConfidence: 0.3,
      ).result,
      VisualFreshness.inconclusive,
    );
    expect(
      interpretScores(
        [0.5, double.nan, 0.5],
        classMap: _map,
        minConfidence: 0.3,
      ).result,
      VisualFreshness.inconclusive,
    );
    expect(
      interpretScores([1, 0], classMap: _map, minConfidence: 0.3).result,
      VisualFreshness.inconclusive,
    );
  });

  test('unverified duplicate or non-official output mappings are rejected', () {
    expect(
      interpretScores(
        [.1, .8, .1],
        classMap: const [
          VisualFreshness.fresh,
          VisualFreshness.fresh,
          VisualFreshness.spoiled,
        ],
        minConfidence: .6,
      ).result,
      VisualFreshness.inconclusive,
    );
    expect(
      interpretScores(
        [.1, .8, .1],
        classMap: const [
          VisualFreshness.fresh,
          VisualFreshness.inconclusive,
          VisualFreshness.spoiled,
        ],
        minConfidence: .6,
      ).result,
      VisualFreshness.inconclusive,
    );
  });

  test(
    'experimental scores require verified output mapping before classification',
    () {
      final unverified = ExperimentalAiResult(
        model: ExperimentalFishModel.gills,
        status: ExperimentalAiStatus.completed,
        message: 'scores only',
        scores: [.1, .8, .1],
      );
      final blocked = interpretExperimentalPrediction(
        unverified,
        classMap: _map,
        minConfidence: .6,
      );
      expect(blocked.result, VisualFreshness.inconclusive);
      expect(blocked.confidence, isNull);
      expect(blocked.unverifiedOutputScore, .8);
      expect(blocked.reason, contains('mapping requires verification'));

      final verified = ExperimentalAiResult(
        model: ExperimentalFishModel.gills,
        status: ExperimentalAiStatus.completed,
        message: 'verified fixture mapping',
        scores: [.1, .8, .1],
        classMappingVerified: true,
      );
      expect(
        interpretExperimentalPrediction(
          verified,
          classMap: _map,
          minConfidence: .6,
        ).result,
        VisualFreshness.inconclusive,
      );
    },
  );

  test('interpretation text mentions the fish part', () {
    expect(
      interpretationText(FishPart.gills, VisualFreshness.fresh),
      contains('gill'),
    );
    expect(
      interpretationText(FishPart.eyes, VisualFreshness.spoiled),
      contains('eye'),
    );
  });
}
