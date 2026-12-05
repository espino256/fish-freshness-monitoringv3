import '../models/visual_inspection.dart';

/// Short, plain-language meaning of an experimental AI result, written for
/// students. Built in (no network); the DeepSeek "Explain" button gives more.
String interpretAiResult({
  required String part,
  required VisualFreshness? prediction,
  double? score,
  double threshold = 0.85,
}) {
  if (prediction == null || prediction == VisualFreshness.inconclusive) {
    return 'The AI could not decide for this photo. This usually happens with '
        'blur, poor lighting, or when the wrong part of the fish fills the '
        'frame. Retake the photo close up in good light, or check the fish by '
        'hand.';
  }
  final p = part.toLowerCase();
  final looks = switch ((p, prediction)) {
    (final s, VisualFreshness.fresh) when s.contains('eye') =>
      'Fresh fish usually have clear, bulging eyes with a black pupil.',
    (final s, VisualFreshness.moderate) when s.contains('eye') =>
      'Slightly cloudy or flattening eyes usually mean the fish is no longer '
          'at its freshest.',
    (final s, VisualFreshness.spoiled) when s.contains('eye') =>
      'Sunken, cloudy or grey eyes are a common sign of spoilage.',
    (final s, VisualFreshness.fresh) when s.contains('gill') =>
      'Fresh gills are usually bright red and moist.',
    (final s, VisualFreshness.moderate) when s.contains('gill') =>
      'Gills turning pink or brownish usually mean the fish is losing '
          'freshness.',
    (final s, VisualFreshness.spoiled) when s.contains('gill') =>
      'Dark brown or grey, slimy gills are a common sign of spoilage.',
    (_, VisualFreshness.fresh) =>
      'Fresh skin is usually shiny, with scales that stick firmly.',
    (_, VisualFreshness.moderate) =>
      'Duller skin or scales that start to loosen usually mean the fish is '
          'losing freshness.',
    _ =>
      'Dull, slimy skin and scales that come off easily are common signs '
          'of spoilage.',
  };
  final sure = score == null
      ? ''
      : score >= threshold
      ? ' The AI is fairly sure (${(score * 100).toStringAsFixed(1)}%).'
      : ' The AI is not very sure (${(score * 100).toStringAsFixed(1)}%, '
            'below ${(threshold * 100).toStringAsFixed(0)}%), so retake the '
            'photo or check by hand.';
  return 'The AI thinks this fish looks ${prediction.label.toLowerCase()}. '
      '$looks$sure This is an experimental estimate: confirm by looking at '
      'and smelling the fish, and by its pH reading if you have one.';
}
