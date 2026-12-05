import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_litert/flutter_litert.dart';
import 'package:crypto/crypto.dart';

import '../../models/experimental_ai.dart';
import 'ai_runtime.dart';

Future<AiRuntime> createAiRuntime(ExperimentalFishModel model) async =>
    _NativeRuntime(await loadModelBytes(model), model.filename);

class _NativeRuntime implements AiRuntime {
  _NativeRuntime(this._bytes, this.filename);
  Uint8List? _bytes;
  final String filename;

  @override
  Future<AiTensorOutput> run(Float32List input) async {
    final bytes = _bytes;
    if (bytes == null) throw StateError('Runtime disposed.');
    // The worker owns construction, invocation and closure. No native pointer,
    // asset-bundle/plugin call, or interpreter crosses an isolate boundary.
    final modelFilename = filename;
    return Isolate.run(() => _infer(bytes, input, modelFilename));
  }

  @override
  Future<void> dispose() async {
    _bytes = null;
  }
}

AiTensorOutput _infer(Uint8List bytes, Float32List input, String filename) {
  InterpreterOptions? options;
  Interpreter? interpreter;
  AiRuntimeException? failure;
  List<double>? resultScores;
  List<int>? resultShape;
  String? resultRuntime;
  var elapsed = 0;
  final evidence = <String, Object?>{
    'loadedModelFilename': filename,
    'loadedModelSha256': sha256.convert(bytes).toString(),
    'modelSha256Verified': true,
    'interpreterInitializationAttempted': true,
    'interpreterInitialized': false,
    'inferenceAttempted': false,
    'inferenceExecuted': false,
    'interpreterClosed': false,
  };
  try {
    options = InterpreterOptions()..threads = 2;
    interpreter = Interpreter.fromBuffer(bytes, options: options);
    evidence['interpreterInitialized'] = true;
    if (interpreter.getInputTensors().length != 1 ||
        interpreter.getOutputTensors().length != 1) {
      throw const AiRuntimeException(
        ExperimentalAiStatus.invalidOutput,
        'Expected exactly one input and one output tensor.',
      );
    }
    final inputTensor = interpreter.getInputTensor(0);
    final outputTensor = interpreter.getOutputTensor(0);
    evidence.addAll({
      'actualInputTensorShape': inputTensor.shape.toList(),
      'actualOutputTensorShape': outputTensor.shape.toList(),
      'actualInputTensorType': inputTensor.type.toString(),
      'actualOutputTensorType': outputTensor.type.toString(),
      'tensorMetadataVerified': false,
    });
    checkTensorContract(
      inputShape: inputTensor.shape,
      outputShape: outputTensor.shape,
      float32:
          inputTensor.type == TensorType.float32 &&
          outputTensor.type == TensorType.float32,
    );
    evidence['tensorMetadataVerified'] = true;
    if (input.length != 224 * 224 * 3) {
      throw const AiRuntimeException(
        ExperimentalAiStatus.invalidOutput,
        'Input has an invalid tensor element count.',
      );
    }
    final scores = Float32List(3);
    evidence['inferenceAttempted'] = true;
    // Respect views instead of accidentally passing unrelated buffer elements.
    final tensor =
        input.offsetInBytes == 0 &&
            input.lengthInBytes == input.buffer.lengthInBytes
        ? input
        : Float32List.fromList(input);
    interpreter.run(tensor.buffer, scores.buffer);
    evidence['inferenceExecuted'] = true;
    resultScores = scores.toList();
    resultShape = interpreter.getOutputTensor(0).shape.toList();
    resultRuntime =
        'flutter_litert 4.2.0 / LiteRT ${Interpreter.version} / CPU';
    elapsed = interpreter.lastInferenceDurationMicroseconds;
  } on AiRuntimeException catch (error) {
    failure = error;
  } on Object catch (error) {
    failure = AiRuntimeException(
      error.toString().toLowerCase().contains('library')
          ? ExperimentalAiStatus.runtimeUnavailable
          : ExperimentalAiStatus.failed,
      'Native model loading or inference failed: $error',
    );
  } finally {
    try {
      interpreter?.close();
      evidence['interpreterClosed'] = interpreter != null;
    } finally {
      options?.delete();
    }
  }
  if (failure != null) {
    throw AiRuntimeException(
      failure.status,
      failure.message,
      evidence: Map.unmodifiable(evidence),
    );
  }
  return AiTensorOutput(
    scores: resultScores!,
    shape: resultShape!,
    runtime: resultRuntime!,
    inferenceMicroseconds: elapsed,
    evidence: Map.unmodifiable(evidence),
  );
}
