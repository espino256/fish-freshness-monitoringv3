import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import '../../models/experimental_ai.dart';

/// Parsed only after byte integrity is established; fails closed on drift.
class GillsModelManifest {
  const GillsModelManifest._();
  static const assetPath =
      'assets/models/aquasense_gills_v3_model_manifest.json';
  static const manifestSha256 =
      'e59bd95075b9cb14ec324f362974ef881ce99e1cf386846056be996d849ef100';

  static Future<GillsModelManifest> load({AssetBundle? bundle}) async {
    final data = await (bundle ?? rootBundle).load(assetPath);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    if (sha256.convert(bytes).toString() != manifestSha256) {
      throw const FormatException('Gills manifest integrity check failed.');
    }
    return parse(jsonDecode(utf8.decode(bytes)));
  }

  static GillsModelManifest parse(Object? value) {
    if (value is! Map) throw const FormatException('Invalid model manifest.');
    final expected = ExperimentalFishModel.gills;
    final input = value['input'];
    final output = value['output'];
    final policy = value['classification_policy'];
    final validation = value['validation_status'];
    bool equal(Object? a, Object b) => jsonEncode(a) == jsonEncode(b);
    if (input is! Map ||
        output is! Map ||
        policy is! Map ||
        validation is! Map ||
        value['model_id'] != 'aquasense_gills_v3' ||
        value['model_version'] != expected.version ||
        value['fish_part'] != 'gills' ||
        value['model_filename'] != expected.filename ||
        value['model_sha256'] != expected.sha256 ||
        value['model_size_bytes'] != 9563456 ||
        value['class_mapping_verified'] != true ||
        !equal(value['class_names'], ['Fresh', 'Moderate', 'Spoiled']) ||
        !equal(value['class_mapping'], {
          'Fresh': 0,
          'Moderate': 1,
          'Spoiled': 2,
        }) ||
        !equal(value['output_index_to_label'], {
          '0': 'Fresh',
          '1': 'Moderate',
          '2': 'Spoiled',
        }) ||
        !equal(input['shape'], expected.inputShape) ||
        input['dtype'] != 'float32' ||
        input['color_order'] != 'RGB' ||
        !equal(input['pixel_range'], [0, 255]) ||
        input['resize_method'] != 'bilinear' ||
        input['normalization_embedded'] != true ||
        input['normalization_formula'] != 'x / 127.5 - 1' ||
        input['external_normalization_required'] != false ||
        !equal(output['shape'], expected.outputShape) ||
        output['dtype'] != 'float32' ||
        output['activation'] != 'softmax' ||
        output['score_type'] != 'uncalibrated_softmax' ||
        policy['experimental_threshold'] != expected.experimentalThreshold ||
        policy['acceptance_rule'] != 'maximum_softmax_score >= threshold' ||
        policy['experimental_only'] != true ||
        policy['abstention_label'] != 'Inconclusive' ||
        policy['invalid_output_policy'] != 'Inconclusive' ||
        validation['experimental_screening_passed'] != true ||
        validation['class_mapping_provenance_verified'] != true ||
        validation['independent_specimen_validation'] != false ||
        validation['official_classification_enabled'] != false ||
        validation['food_safety_certification'] != false) {
      throw const FormatException(
        'Model manifest, registry, class mapping or preprocessing contract disagree.',
      );
    }
    return const GillsModelManifest._();
  }
}

/// AquaSense V8 (eyes, scales): checks the exported metadata.json against the
/// registry before the model is used; fails closed on any disagreement.
class V8ModelMetadata {
  const V8ModelMetadata._();

  static Future<V8ModelMetadata> load(
    ExperimentalFishModel model, {
    AssetBundle? bundle,
  }) async {
    final path = model.v8MetadataPath;
    if (path == null) {
      throw const FormatException('Model has no V8 metadata.');
    }
    final text = await (bundle ?? rootBundle).loadString(path);
    return parse(model, jsonDecode(text));
  }

  static V8ModelMetadata parse(ExperimentalFishModel model, Object? value) {
    bool equal(Object? a, Object b) => jsonEncode(a) == jsonEncode(b);
    if (value is! Map) throw const FormatException('Invalid V8 metadata.');
    final input = value['input'];
    final output = value['output'];
    final variants = value['tflite_variants'];
    if (input is! Map ||
        output is! Map ||
        variants is! Map ||
        value['primary_tflite'] != model.filename ||
        !equal(input['shape'], model.inputShape) ||
        input['dtype'] != 'float32' ||
        input['color_order'] != 'RGB' ||
        !equal(input['pixel_range'], [0, 255]) ||
        !equal(output['shape'], model.outputShape) ||
        !equal(output['labels'], ['Fresh', 'Moderate', 'Spoiled'])) {
      throw const FormatException(
        'V8 metadata, registry, class order or preprocessing contract disagree.',
      );
    }
    return const V8ModelMetadata._();
  }
}

/// Verifies the manifest/metadata that belongs to [model].
Future<void> verifyModelManifest(
  ExperimentalFishModel model, {
  AssetBundle? bundle,
}) async {
  if (model.isV8) {
    await V8ModelMetadata.load(model, bundle: bundle);
  } else {
    await GillsModelManifest.load(bundle: bundle);
  }
}
