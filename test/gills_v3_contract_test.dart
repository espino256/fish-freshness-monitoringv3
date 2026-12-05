import 'dart:async';
import 'dart:convert';

import 'package:aqua_sense/models/experimental_ai.dart';
import 'package:aqua_sense/models/inspection_ai_evidence.dart';
import 'package:aqua_sense/models/inspection_entry.dart';
import 'package:aqua_sense/models/ph_measurement.dart';
import 'package:aqua_sense/models/telemetry.dart';
import 'package:aqua_sense/models/visual_inspection.dart';
import 'package:aqua_sense/models/visual_inspection_history.dart';
import 'package:aqua_sense/screens/history_screen.dart';
import 'package:aqua_sense/services/ai/ai_runtime.dart';
import 'support/browser_runtime_stub.dart'
    if (dart.library.js_interop) 'package:aqua_sense/services/ai/ai_runtime_web.dart'
    as browser;
import 'package:aqua_sense/services/ai/model_registry.dart';
import 'package:aqua_sense/services/ai_inference_service.dart';
import 'package:aqua_sense/services/cloud_history_service.dart';
import 'package:aqua_sense/services/freshness_interpreter.dart';
import 'package:aqua_sense/services/local_history_store.dart';
import 'package:aqua_sense/services/visual_inspection_service.dart';
import 'package:aqua_sense/services/workspace_data.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_inference_service_test.dart' show detailedImage;
import 'support/fake_ai_runtime.dart';
import 'support/browser_test_assets.dart';

ExperimentalAiResult prediction(double score) => ExperimentalAiResult(
  model: ExperimentalFishModel.gills,
  status: ExperimentalAiStatus.completed,
  classMappingVerified: true,
  message: 'Synthetic software fixture; not fish validation.',
  scores: [score, (1 - score) / 2, (1 - score) / 2],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  configureBrowserTestAssets();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('actual bundled Gills V3 and manifest match pinned SHA-256', () async {
    final bytes = await loadModelBytes(ExperimentalFishModel.gills);
    expect(bytes.length, 9563456);
    expect(
      sha256.convert(bytes).toString(),
      ExperimentalFishModel.gills.sha256,
    );
    expect(await GillsModelManifest.load(), isA<GillsModelManifest>());
  });

  test(
    'tampered model and manifest fail closed before interpreter creation',
    () async {
      for (final asset in [
        ExperimentalFishModel.gills.assetPath,
        GillsModelManifest.assetPath,
      ]) {
        await expectLater(
          loadModelBytes(
            ExperimentalFishModel.gills,
            bundle: _CorruptAsset(asset),
          ),
          throwsA(isA<AiRuntimeException>()),
        );
      }
    },
  );

  test(
    'manifest parser rejects mapping, policy, normalization, version and shape drift',
    () async {
      final original = await rootBundle.loadString(
        GillsModelManifest.assetPath,
      );
      final mutations = <void Function(Map<String, dynamic>)>[
        (m) => m['class_mapping']['Fresh'] = 2,
        (m) => m['output_index_to_label']['0'] = 'Spoiled',
        (m) => m['classification_policy']['experimental_threshold'] = .6,
        (m) => m['input']['external_normalization_required'] = true,
        (m) => m['input']['pixel_range'] = [-1, 1],
        (m) => m['input']['shape'] = [1, 256, 256, 3],
        (m) => m['output']['shape'] = [1, 4],
        (m) => m['validation_status']['official_classification_enabled'] = true,
        (m) => m['model_version'] = '4.0',
      ];
      for (final mutate in mutations) {
        final document = jsonDecode(original) as Map<String, dynamic>;
        mutate(document);
        expect(() => GillsModelManifest.parse(document), throwsFormatException);
      }
    },
  );

  test('0.85 is accepted experimentally; immediately below abstains', () {
    expect(prediction(.85).experimentalPrediction, 'Fresh');
    expect(prediction(.850001).experimentalPrediction, 'Fresh');
    expect(prediction(.849999).experimentalPrediction, isNull);
    for (final score in [.849999, .85, .99]) {
      final verdict = interpretExperimentalPrediction(
        prediction(score),
        classMap: const [
          VisualFreshness.spoiled,
          VisualFreshness.fresh,
          VisualFreshness.moderate,
        ],
        minConfidence: 0,
      );
      expect(verdict.result, VisualFreshness.inconclusive);
      expect(verdict.confidence, isNull);
    }
  });

  test('verified outputs use Fresh/Moderate/Spoiled fixed mapping only', () {
    for (var i = 0; i < 3; i++) {
      final ai = ExperimentalAiResult(
        model: ExperimentalFishModel.gills,
        status: ExperimentalAiStatus.completed,
        message: 'Synthetic fixture',
        classMappingVerified: true,
        scores: [for (var j = 0; j < 3; j++) j == i ? .9 : .05],
      );
      expect(ai.experimentalPrediction, ['Fresh', 'Moderate', 'Spoiled'][i]);
      expect(ai.model.officialClassificationEnabled, isFalse);
    }
    expect(ExperimentalFishModel.gills.classNameForOutput(-1), isNull);
    expect(ExperimentalFishModel.gills.classNameForOutput(3), isNull);
  });

  test('browser runtime clearly abstains without returning scores', () async {
    await expectLater(
      browser.createAiRuntime(ExperimentalFishModel.gills),
      throwsA(
        isA<AiRuntimeException>()
            .having(
              (e) => e.status,
              'status',
              ExperimentalAiStatus.runtimeUnavailable,
            )
            .having((e) => e.message, 'reason', contains('browser inference')),
      ),
    );
  });

  test('duplicate in-flight request runs the interpreter once', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    final runtime = FakeAiRuntime()
      ..onRun = () async {
        started.complete();
        await release.future;
      };
    final service = AiInferenceService(runtimeFactory: (_) async => runtime);
    addTearDown(service.dispose);
    final request = VisualInspectionRequest(detailedImage(), FishPart.gills);
    final first = service.analyze(request);
    final second = service.analyze(request);
    expect(identical(first, second), isTrue);
    await started.future;
    release.complete();
    await Future.wait([first, second]);
    expect(runtime.calls, 1);
  });

  test(
    'only recorded same-session measurements link; diagnostics are isolated',
    () {
      final now = DateTime.utc(2026, 11, 30);
      PhMeasurementRecord record({
        String source = 'Manual Entry',
        double ph = 6.4,
        String session = 'F1',
        DateTime? time,
      }) => PhMeasurementRecord(
        id: 'measurement-1',
        fishOrSessionId: session,
        ph: ph,
        status: 'EXPERIMENTAL',
        source: source,
        timestamp: time ?? now.subtract(const Duration(days: 1)),
      );
      expect(
        canAssociateInspectionMeasurement(record(), 'F1', now),
        isTrue,
        reason:
            'An explicit historical record is permitted, with its timestamp retained.',
      );
      for (final source in [
        'WATER',
        'BUFFER7',
        'BUFFER4',
        'DIAGNOSTIC',
        'sensor_tests',
      ]) {
        expect(
          canAssociateInspectionMeasurement(record(source: source), 'F1', now),
          isFalse,
        );
      }
      expect(
        canAssociateInspectionMeasurement(record(ph: double.nan), 'F1', now),
        isFalse,
      );
      expect(
        canAssociateInspectionMeasurement(record(session: 'F2'), 'F1', now),
        isFalse,
      );
      expect(
        canAssociateInspectionMeasurement(
          record(time: now.add(const Duration(seconds: 1))),
          'F1',
          now,
        ),
        isFalse,
      );
    },
  );

  test('save boundary rejects official results and unrecorded pH', () {
    InspectionDraft draft({
      VisualFreshness result = VisualFreshness.inconclusive,
      double? ph,
      double? confidence,
    }) => InspectionDraft(
      fishId: 'F1',
      part: FishPart.gills,
      result: result,
      model: ExperimentalFishModel.gills,
      width: 224,
      height: 224,
      inferenceStatus: 'completed',
      ph: ph,
      confidence: confidence,
    );
    expect(
      () => draft(result: VisualFreshness.fresh).validate(),
      throwsStateError,
    );
    expect(() => draft(ph: 6.4).validate(), throwsStateError);
    expect(() => draft(confidence: .99).validate(), throwsStateError);
  });

  test(
    'experimental evidence survives cloud parsing, local save/reload and CSV without official result',
    () async {
      final evidence = InspectionAiEvidence.fromResult(prediction(.9));
      final cloud = VisualInspectionHistoryRecord.fromFirebase('cloud-1', {
        'part': 'gills',
        'timestamp': DateTime.utc(2026).millisecondsSinceEpoch,
        'classification': 'Unable to classify',
        'imageUsable': true,
        'width': 224,
        'height': 224,
        'experimentalModel': ExperimentalFishModel.gills.filename,
        'inferenceStatus': 'completed',
        'notes': evidence.encode(),
      });
      final entry = InspectionEntry.fromVisual(cloud);
      expect(InspectionAiEvidence.decode(entry.notes)!.prediction, 'Fresh');
      expect(entry.result, VisualFreshness.inconclusive);
      expect(entry.confidence, isNull);
      final data = WorkspaceData(
        live: const Stream<List<Telemetry>>.empty(),
        readings: const Stream<List<Telemetry>>.empty(),
      );
      addTearDown(data.dispose);
      final draft = InspectionDraft(
        fishId: 'F1',
        part: FishPart.gills,
        result: VisualFreshness.inconclusive,
        model: ExperimentalFishModel.gills,
        width: 224,
        height: 224,
        inferenceStatus: 'completed',
        experimentalAi: prediction(.9),
        inspectionId: 'local-fixed-1',
      );
      await data.saveInspection(draft);
      await data.saveInspection(draft);
      final reloaded = await LocalHistoryStore().loadInspections();
      expect(reloaded, hasLength(1));
      expect(InspectionAiEvidence.decode(reloaded.single.notes)!.score, .9);
      expect(reloaded.single.result, VisualFreshness.inconclusive);
      final csv = historyRowsCsv(buildHistoryRows(data));
      expect(csv, contains('Experimental prediction'));
      expect(csv, contains('3.0.0-experimental'));
    },
  );

  test('human-note edits preserve experimental evidence even when emptied', () {
    final original = InspectionAiEvidence.fromResult(prediction(.9)).encode();
    final updated = InspectionAiEvidence.mergeHumanNotes(
      original,
      'Observed gills',
    );
    expect(InspectionAiEvidence.decode(updated)!.humanNotes, 'Observed gills');
    expect(
      InspectionAiEvidence.decode(
        InspectionAiEvidence.mergeHumanNotes(updated, ''),
      )!.prediction,
      'Fresh',
    );
    expect(InspectionAiEvidence.decode('old human notes'), isNull);
  });
}

class _CorruptAsset extends CachingAssetBundle {
  _CorruptAsset(this.corrupt);
  final String corrupt;
  @override
  Future<ByteData> load(String key) async {
    final data = await rootBundle.load(key);
    if (key != corrupt) return data;
    final bytes = Uint8List.fromList(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    bytes[bytes.length ~/ 2] ^= 1;
    return ByteData.sublistView(bytes);
  }
}
