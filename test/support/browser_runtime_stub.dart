import 'package:aqua_sense/models/experimental_ai.dart';
import 'package:aqua_sense/services/ai/ai_runtime.dart';

// VM regression tests can assert the browser-unavailable contract without
// importing JS-only interpreter types. Real browser runs import the real code.
Future<AiRuntime> createAiRuntime(ExperimentalFishModel model) async {
  throw AiRuntimeException(
    ExperimentalAiStatus.runtimeUnavailable,
    'Inconclusive: browser inference is unavailable in this VM test.',
  );
}
