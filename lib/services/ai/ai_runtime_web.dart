import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_litert/flutter_litert.dart';

import '../../models/experimental_ai.dart';
import 'ai_runtime.dart';
import 'batch_one_model.dart';

/// Browser inference (Flutter Web) for the AquaSense V8 eyes/scales models,
/// via Google's LiteRT.js (WASM) bundled with flutter_litert.
///
/// The same hash-verified bytes and metadata gate as Android are used
/// (loadModelBytes). LiteRT.js needs static shapes, so the dynamic batch
/// dimension is bound to 1 in a copy (weights untouched). Gills V3 stays
/// Android-only because its verified native JPEG decoder cannot run in a browser.
Future<AiRuntime> createAiRuntime(ExperimentalFishModel model) async {
  if (!model.webInferenceEnabled) {
    throw AiRuntimeException(
      ExperimentalAiStatus.runtimeUnavailable,
      'Inconclusive: browser inference for ${model.part.label} is unavailable in this release. '
      'Use a supported Android device for experimental inference. '
      'Independent freshness validation is pending; official classification is disabled.',
    );
  }
  final original = await loadModelBytes(model);
  final Uint8List bound;
  try {
    bound = specializeBatchOne(original);
  } on FormatException catch (error) {
    throw AiRuntimeException(
      ExperimentalAiStatus.runtimeUnavailable,
      'Model could not be prepared for the browser runtime: ${error.message}',
    );
  }
  try {
    final interpreter = await LiteRtInterpreter.fromBytes(
      bound,
      accelerator: 'wasm',
    );
    return _WebRuntime(
      interpreter,
      model.filename,
      sha256.convert(original).toString(),
    );
  } on Object catch (error) {
    throw AiRuntimeException(
      ExperimentalAiStatus.runtimeUnavailable,
      'Browser AI runtime (LiteRT.js) could not start: $error',
    );
  }
}

class _WebRuntime implements AiRuntime {
  _WebRuntime(this._interpreter, this.filename, this.modelSha256);
  LiteRtInterpreter? _interpreter;
  final String filename;
  final String modelSha256;

  @override
  Future<AiTensorOutput> run(Float32List input) async {
    final interpreter = _interpreter;
    if (interpreter == null || interpreter.isClosed) {
      throw StateError('Runtime disposed.');
    }
    final evidence = <String, Object?>{
      'loadedModelFilename': filename,
      'loadedModelSha256': modelSha256,
      'modelSha256Verified': true,
      'interpreterInitializationAttempted': true,
      'interpreterInitialized': true,
      'inferenceAttempted': false,
      'inferenceExecuted': false,
      'browserRuntime': 'LiteRT.js (${interpreter.activeAccelerator})',
      'batchDimensionBoundToOne': true,
    };
    if (input.length != 224 * 224 * 3) {
      throw AiRuntimeException(
        ExperimentalAiStatus.invalidOutput,
        'Input has an invalid tensor element count.',
        evidence: Map.unmodifiable(evidence),
      );
    }
    final scores = Float32List(3);
    evidence['inferenceAttempted'] = true;
    final watch = Stopwatch()..start();
    try {
      await interpreter.runForMultipleInputs(
        <Object>[Float32List.fromList(input)],
        <int, Object>{0: scores},
      );
    } on Object catch (error) {
      throw AiRuntimeException(
        ExperimentalAiStatus.failed,
        'Browser inference failed: $error',
        evidence: Map.unmodifiable(evidence),
      );
    }
    watch.stop();
    evidence['inferenceExecuted'] = true;
    final elapsed = interpreter.lastInferenceDurationMicroseconds;
    return AiTensorOutput(
      scores: scores.toList(),
      shape: const [1, 3],
      runtime:
          'flutter_litert 4.2.0 / LiteRT.js / ${interpreter.activeAccelerator}',
      inferenceMicroseconds: elapsed > 0 ? elapsed : watch.elapsedMicroseconds,
      evidence: Map.unmodifiable(evidence),
    );
  }

  @override
  Future<void> dispose() async {
    final interpreter = _interpreter;
    _interpreter = null;
    if (interpreter != null && !interpreter.isClosed) interpreter.close();
  }
}
