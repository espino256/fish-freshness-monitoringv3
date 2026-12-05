import '../models/visual_inspection.dart';
import '../models/experimental_ai.dart';

/// Outcome of turning raw model scores into a freshness label.
class FreshnessVerdict {
  const FreshnessVerdict({
    required this.result,
    this.confidence,
    this.unverifiedOutputScore,
    this.reason,
  });
  final VisualFreshness result;

  /// Highest class probability (0..1) when the scores were valid.
  final double? confidence;

  /// Largest raw score when the index mapping is unverified. This is not a
  /// calibrated class confidence and must never be persisted as one.
  final double? unverifiedOutputScore;

  /// Validation message when no official category can safely be assigned.
  final String? reason;
}

/// Maps the model's three softmax outputs to a label using [classMap]
/// (output index → freshness) and the user's minimum confidence.
///
/// The exported models ship without a label file, so the mapping is a user
/// setting; below [minConfidence] or on a tie the result cannot be classified.
FreshnessVerdict interpretScores(
  List<double> scores, {
  required List<VisualFreshness> classMap,
  required double minConfidence,
}) {
  if (scores.length != 3 ||
      classMap.length != 3 ||
      classMap.toSet().length != 3 ||
      classMap.contains(VisualFreshness.inconclusive) ||
      scores.any((s) => !s.isFinite || s < 0 || s > 1)) {
    return const FreshnessVerdict(
      result: VisualFreshness.inconclusive,
      reason: 'The model did not return a valid result.',
    );
  }
  var top = 0;
  for (var i = 1; i < 3; i++) {
    if (scores[i] > scores[top]) top = i;
  }
  final tied = [
    for (var i = 0; i < 3; i++)
      if (scores[i] == scores[top]) i,
  ];
  final confidence = scores[top];
  if (tied.length > 1) {
    return FreshnessVerdict(
      result: VisualFreshness.inconclusive,
      confidence: confidence,
      reason: 'Two classes scored equally.',
    );
  }
  if (confidence < minConfidence) {
    return FreshnessVerdict(
      result: VisualFreshness.inconclusive,
      confidence: confidence,
      reason:
          'Confidence ${(confidence * 100).toStringAsFixed(1)}% is below your '
          '${(minConfidence * 100).round()}% minimum.',
    );
  }
  return FreshnessVerdict(result: classMap[top], confidence: confidence);
}

/// Official classification remains disabled even when output provenance is known.
/// Legacy preferences are accepted for API compatibility and cannot alter the
/// fixed experimental decision made by ExperimentalAiResult.
FreshnessVerdict interpretExperimentalPrediction(
  ExperimentalAiResult prediction, {
  required List<VisualFreshness> classMap,
  required double minConfidence,
}) {
  if (prediction.status != ExperimentalAiStatus.completed) {
    return FreshnessVerdict(
      result: VisualFreshness.inconclusive,
      reason: prediction.message,
    );
  }
  if (!prediction.classMappingVerified) {
    return FreshnessVerdict(
      result: VisualFreshness.inconclusive,
      unverifiedOutputScore: prediction.hasValidDistribution
          ? prediction.scores.reduce((a, b) => a > b ? a : b)
          : null,
      reason:
          'The model output mapping requires verification before its scores can be classified.',
    );
  }
  if (!prediction.hasValidDistribution) {
    return const FreshnessVerdict(
      result: VisualFreshness.inconclusive,
      reason: 'The model did not return a valid result.',
    );
  }
  return FreshnessVerdict(
    result: VisualFreshness.inconclusive,
    reason: prediction.message,
  );
}

/// Plain-language reading shown under the result.
String interpretationText(FishPart part, VisualFreshness result) {
  final subject = switch (part) {
    FishPart.gills => 'gill colour and texture',
    FishPart.eyes => 'eye clarity and shape',
    FishPart.skinScales => 'skin and scale condition',
  };
  final fresh = switch (part) {
    FishPart.gills => 'bright red, moist and intact',
    FishPart.eyes => 'clear, bulging and bright',
    FishPart.skinScales => 'shiny, firmly attached and moist',
  };
  final spoiled = switch (part) {
    FishPart.gills => 'brown or grey, slimy or dull',
    FishPart.eyes => 'cloudy, sunken and dull',
    FishPart.skinScales => 'dull, loose and slimy',
  };
  return switch (result) {
    VisualFreshness.fresh =>
      'The $subject scored closest to the Fresh class (typically $fresh).',
    VisualFreshness.moderate =>
      'The $subject scored closest to the Moderate class: quality is '
          'declining. Check the fish soon.',
    VisualFreshness.spoiled =>
      'The $subject scored closest to the Spoiled class (typically '
          '$spoiled). Avoid selling or eating this fish.',
    VisualFreshness.inconclusive =>
      'Unable to classify. Please retake the image.',
  };
}
