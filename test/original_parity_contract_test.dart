import 'package:flutter_test/flutter_test.dart';

import 'support/original_parity_contract.dart';

// Synthetic contract fixtures only. These tests do not establish image parity.
void main() {
  test('threshold and class mapping remain fixed for reference decisions', () {
    expect(experimentalDecision([.85, .1, .05]), 'Fresh');
    expect(experimentalDecision([.849999, .1, .050001]), 'Inconclusive');
    expect(experimentalDecision([.05, .9, .05]), 'Moderate');
    expect(experimentalDecision([.05, .05, .9]), 'Spoiled');
    expect(rawReferenceClass([.5, .5, 0]), 'Tie');
    expect(
      () => experimentalDecision([double.nan, 0, 1]),
      throwsFormatException,
    );
    expect(() => experimentalDecision([.5, .5, .5]), throwsFormatException);
  });
  test('comparison records numerical differences without hiding failures', () {
    final comparison = numericalDifference([1, 2, 3], [1.001, 2, 3.01], .002);
    expect(comparison['passed'], false);
    expect(comparison['elements_outside_tolerance'], 1);
    expect(comparison['maximum_absolute_difference'], closeTo(.01, 1e-12));
    expect(
      () => numericalDifference([double.infinity], [1], .1),
      throwsFormatException,
    );
    expect(
      () => numericalDifference([1], [1], double.nan),
      throwsFormatException,
    );
  });
  test('bundle paths cannot escape the local reference server', () {
    final base = Uri.parse('http://127.0.0.1:43187/reference_bundle.json');
    expect(referenceAssetUri(base, 'images/000.jpg').path, '/images/000.jpg');
    for (final path in [
      '../secrets',
      'images/%2e%2e/file',
      'https://example.com/file',
      '/absolute',
      '//other/file',
      'image?query',
    ]) {
      expect(() => referenceAssetUri(base, path), throwsFormatException);
    }
  });
  test(
    'original reference validation rejects synthetic kind and altered policy',
    () {
      Map<String, dynamic> fixture() => {
        'schema_version': 1,
        'kind': 'original_fish_image_tflite_reference',
        'model_sha256': gillsOriginalModelSha256,
        'threshold': .85,
        'official_classification_enabled': false,
        'independent_freshness_validation': false,
        'normalization_embedded': true,
        'color_order': 'RGB',
        'score_absolute_tolerance': .0001,
        'tensor_absolute_tolerance': .001,
        'class_names': originalClassNames,
        'input_shape': [1, 224, 224, 3],
        'output_shape': [1, 3],
        'input_dtype': 'float32',
        'output_dtype': 'float32',
        'pixel_range': [0, 255],
        'provenance': {
          'source_kind': 'original_fish_images',
          'original_preprocessing_confirmed': true,
        },
        'samples': [
          {'contract_fixture_only': true},
        ],
      };
      expect(() => validateOriginalReference(fixture()), returnsNormally);
      for (final patch in [
        {'kind': 'synthetic_software_reference'},
        {'model_sha256': 'changed'},
        {'threshold': .6},
        {'official_classification_enabled': true},
        {'score_absolute_tolerance': .1},
      ]) {
        expect(
          () => validateOriginalReference(fixture()..addAll(patch)),
          throwsFormatException,
        );
      }
    },
  );
}
