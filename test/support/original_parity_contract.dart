import 'dart:math' as math;

const gillsOriginalModelSha256 =
    'dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e';
const originalClassNames = ['Fresh', 'Moderate', 'Spoiled'];

String rawReferenceClass(List<double> scores) {
  experimentalDecision(scores); // Reject invalid scores before ranking.
  final top = scores.reduce(math.max);
  final indices = [
    for (var i = 0; i < 3; i++)
      if (scores[i] == top) i,
  ];
  return indices.length == 1 ? originalClassNames[indices.single] : 'Tie';
}

String experimentalDecision(List<double> scores) {
  if (scores.length != 3 ||
      scores.any((s) => !s.isFinite || s < 0 || s > 1) ||
      (scores.reduce((a, b) => a + b) - 1).abs() > 1e-5) {
    throw const FormatException('Invalid reference softmax distribution.');
  }
  final top = scores.reduce(math.max);
  final indices = [
    for (var i = 0; i < 3; i++)
      if (scores[i] == top) i,
  ];
  return top >= .85 && indices.length == 1
      ? originalClassNames[indices.single]
      : 'Inconclusive';
}

Map<String, Object> numericalDifference(
  List<double> reference,
  List<double> actual,
  double tolerance,
) {
  if (reference.length != actual.length ||
      reference.isEmpty ||
      !tolerance.isFinite ||
      tolerance < 0) {
    throw const FormatException('Incompatible numerical comparison.');
  }
  var maximum = 0.0, total = 0.0;
  var outside = 0;
  for (var i = 0; i < reference.length; i++) {
    if (!reference[i].isFinite || !actual[i].isFinite) {
      throw const FormatException('Non-finite comparison.');
    }
    final difference = (reference[i] - actual[i]).abs();
    maximum = math.max(maximum, difference);
    total += difference;
    if (difference > tolerance) outside++;
  }
  return {
    'maximum_absolute_difference': maximum,
    'mean_absolute_difference': total / reference.length,
    'elements_outside_tolerance': outside,
    'absolute_tolerance': tolerance,
    'passed': outside == 0,
  };
}

void validateOriginalReference(Map<String, dynamic> value) {
  if (value['schema_version'] != 1 ||
      value['kind'] != 'original_fish_image_tflite_reference' ||
      value['model_sha256'] != gillsOriginalModelSha256 ||
      value['threshold'] != .85 ||
      value['official_classification_enabled'] != false ||
      value['independent_freshness_validation'] != false ||
      value['normalization_embedded'] != true ||
      value['color_order'] != 'RGB' ||
      value['score_absolute_tolerance'] != .0001 ||
      value['tensor_absolute_tolerance'] != .001 ||
      value['class_names'].toString() != originalClassNames.toString() ||
      value['input_shape'].toString() != [1, 224, 224, 3].toString() ||
      value['output_shape'].toString() != [1, 3].toString() ||
      value['input_dtype'] != 'float32' ||
      value['output_dtype'] != 'float32' ||
      value['pixel_range'].toString() != [0, 255].toString() ||
      value['provenance'] is! Map ||
      value['provenance']['source_kind'] != 'original_fish_images' ||
      value['provenance']['original_preprocessing_confirmed'] != true ||
      value['samples'] is! List ||
      (value['samples'] as List).isEmpty) {
    throw const FormatException(
      'Original reference identity, provenance or policy mismatch.',
    );
  }
}

Uri referenceAssetUri(Uri manifest, String path) {
  // Reject encoded/normalized traversal before Uri.parse can collapse segments.
  if (!RegExp(r'^[A-Za-z0-9_./-]+$').hasMatch(path) ||
      path.split('/').any((part) => part == '..' || part == '.')) {
    throw const FormatException(
      'Reference path must be a plain bundle-relative path.',
    );
  }
  final relative = Uri.parse(path);
  if (relative.hasScheme ||
      relative.hasAuthority ||
      relative.path.startsWith('/') ||
      relative.hasQuery ||
      relative.hasFragment ||
      relative.pathSegments.any(
        (s) => s == '..' || s == '.' || s.contains('\\'),
      ) ||
      relative.pathSegments.isEmpty) {
    throw const FormatException(
      'Reference path must stay inside the served bundle.',
    );
  }
  return manifest.resolve(path);
}
