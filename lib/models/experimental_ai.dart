import 'visual_inspection.dart';

/// Model registry. Preserved legacy assets are never enabled by a preference.
enum ExperimentalFishModel {
  gills(
    FishPart.gills,
    'aquasense_gills_v3_model.tflite',
    'dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e',
  ),
  // AquaSense V8 (EfficientNetV2-B0, 2026-12-02). Experimental only:
  // see docs/aquasense_v8/README.md for its (incomplete) validation status.
  eyes(
    FishPart.eyes,
    'aquasense_eyes_v8_fp16.tflite',
    'ba4e81d15ee449ef2d86925b10c0a616e0a197e4c2285b972ee1b589bef40c6c',
  ),
  scales(
    FishPart.skinScales,
    'aquasense_scales_v8_fp16.tflite',
    '803622686593145677bb5d695405be900de36e71131c8b1192a52019dac69914',
  ),
  scalesFinetuned(
    FishPart.skinScales,
    'aquasense_scales_finetuned_model.tflite',
    'd1dcf791f02e38696e912e37a4e8a648ec6dc17a3fd8ba6685bd7e99304a5d7e',
  );

  const ExperimentalFishModel(this.part, this.filename, this.sha256);
  final FishPart part;
  final String filename;
  final String sha256;
  String get assetPath => switch (this) {
    eyes => 'assets/models/v8/eyes/$filename',
    scales => 'assets/models/v8/scales/$filename',
    _ => 'assets/models/$filename',
  };

  /// V8 models ship a metadata.json next to the .tflite; Gills V3 has its own manifest.
  bool get isV8 => this == eyes || this == scales;
  String? get v8MetadataPath => switch (this) {
    eyes => 'assets/models/v8/eyes/metadata.json',
    scales => 'assets/models/v8/scales/metadata.json',
    _ => null,
  };
  String get version => switch (this) {
    gills => '3.0.0-experimental',
    eyes => '8.0.0-experimental (EfficientNetV2-B0)',
    scales => '8.0.0-experimental (EfficientNetV2-B0)',
    scalesFinetuned =>
      'Skin/Scales V3 (screening not passed; legacy asset disabled)',
  };
  bool get isCandidate => this == scalesFinetuned;
  bool get experimentalInferenceEnabled =>
      this == gills || this == eyes || this == scales;
  bool get modelAvailable => experimentalInferenceEnabled;

  /// Browser (Flutter Web) inference via LiteRT.js: V8 eyes/scales only.
  /// Gills V3 needs its verified native JPEG decoder, which browsers lack.
  bool get webInferenceEnabled => isV8;
  bool get independentlyValidated => false;
  bool get officialClassificationEnabled => false;
  List<int> get inputShape => const [1, 224, 224, 3];
  List<int> get outputShape => const [1, 3];
  double get experimentalThreshold => 0.85;
  String get preprocessing =>
      'RGB float32 0–255; bilinear 224x224; normalization embedded';
  String get platformCapability => isV8
      ? 'Android native CPU; browser (LiteRT.js WASM)'
      : 'Android native CPU; browser inference unavailable for this release';
  String get screeningReason =>
      '${part.label} model has not passed validation screening. Active inference is disabled.';

  /// Gills V3 and the V8 eyes/scales exports have hash-linked output order
  /// (Fresh, Moderate, Spoiled). A result additionally requires the verified
  /// manifest/metadata and the fixed experimental acceptance gate.
  String? classNameForOutput(int index) =>
      experimentalInferenceEnabled && index >= 0 && index < 3
      ? const ['Fresh', 'Moderate', 'Spoiled'][index]
      : null;

  static ExperimentalFishModel forPart(FishPart part) => switch (part) {
    FishPart.gills => gills,
    FishPart.eyes => eyes,
    FishPart.skinScales => scales,
  };
}

enum ExperimentalAiStatus {
  running('Running'),
  completed('Inference completed'),
  qualityRejected('Not run: image checks failed'),
  modelUnavailable('Model unavailable'),
  runtimeUnavailable('Runtime unavailable'),
  invalidOutput('Invalid model output'),
  failed('Inference failed'),
  disposed('Inspection closed');

  const ExperimentalAiStatus(this.label);
  final String label;
}

/// Experimental scores/prediction only; never an official freshness or pH result.
class ExperimentalAiResult {
  ExperimentalAiResult({
    required this.model,
    required this.status,
    required this.message,
    List<double> scores = const [],
    this.classMappingVerified = false,
    this.runtime,
    this.inferenceMicroseconds,
    this.diagnostics = const {},
  }) : scores = List.unmodifiable(scores);

  final ExperimentalFishModel model;
  final ExperimentalAiStatus status;
  final String message;
  final List<double> scores;

  /// True only when provenance verifies the exact output-index mapping for this model hash.
  final bool classMappingVerified;
  final String? runtime;
  final int? inferenceMicroseconds;
  final Map<String, Object?> diagnostics;

  /// Numerical consistency only; this is never scientific validation.
  bool get hasValidDistribution =>
      status == ExperimentalAiStatus.completed &&
      scores.length == 3 &&
      scores.every((s) => s.isFinite && s >= 0 && s <= 1) &&
      (scores.fold<double>(0, (sum, s) => sum + s) - 1).abs() <= 1e-5;

  List<int> get leadingOutputIndices {
    if (!hasValidDistribution) {
      return const [];
    }
    final maximum = scores.reduce((a, b) => a > b ? a : b);
    return List.unmodifiable([
      for (var i = 0; i < scores.length; i++)
        if (scores[i] == maximum) i,
    ]);
  }

  double? get modelScore =>
      hasValidDistribution ? scores.reduce((a, b) => a > b ? a : b) : null;

  String? get highestScoringClass =>
      hasValidDistribution && classMappingVerified
      ? (leadingOutputIndices.length == 1
            ? model.classNameForOutput(leadingOutputIndices.single)
            : 'Tie')
      : null;

  Map<String, Object?> diagnosticReport(String imageSource) => {
    ...diagnostics,
    'imageSource': imageSource,
    'selectedFishPart': diagnostics['selectedFishPart'] ?? model.part.name,
    'modelFishPart': model.part.name,
    'modelFilename': model.filename,
    'modelVersion': model.version,
    'expectedModelSha256': model.sha256,
    'runtime': runtime,
    'analysisStatus': status.name,
    'classMappingVerified': classMappingVerified,
    'classMapping': classMappingVerified
        ? const {'Fresh': 0, 'Moderate': 1, 'Spoiled': 2}
        : null,
    'outputScores': hasValidDistribution
        ? {'Fresh': scores[0], 'Moderate': scores[1], 'Spoiled': scores[2]}
        : null,
    'highestScoringClass': highestScoringClass,
    'maximumSoftmaxScore': modelScore,
    'experimentalThreshold': model.experimentalThreshold,
    'thresholdDecision': experimentalPrediction ?? 'Inconclusive',
    'inconclusiveReason': experimentalPrediction == null ? message : null,
    'officialClassificationEnabled': false,
    'independentFreshnessValidationCompleted': false,
    'officialResult': 'Inconclusive',
    'officialInconclusiveReason':
        'Independent freshness validation is pending.',
    'originalColabImageParityVerified': false,
  };

  /// A named experimental prediction never changes the official outcome.
  String? get experimentalPrediction =>
      model.experimentalInferenceEnabled &&
          classMappingVerified &&
          modelScore != null &&
          modelScore! >= model.experimentalThreshold &&
          leadingOutputIndices.length == 1
      ? model.classNameForOutput(leadingOutputIndices.single)
      : null;

  /// The top class even below the threshold (shown as low confidence).
  String? get bestGuess =>
      model.experimentalInferenceEnabled &&
          classMappingVerified &&
          hasValidDistribution &&
          leadingOutputIndices.length == 1
      ? model.classNameForOutput(leadingOutputIndices.single)
      : null;

  /// What the app shows: the confident prediction, else the best guess.
  String? get displayPrediction => experimentalPrediction ?? bestGuess;

  bool get lowConfidence => experimentalPrediction == null && bestGuess != null;

  bool get canSave =>
      status != ExperimentalAiStatus.running &&
      status != ExperimentalAiStatus.disposed &&
      status != ExperimentalAiStatus.qualityRejected;
}
