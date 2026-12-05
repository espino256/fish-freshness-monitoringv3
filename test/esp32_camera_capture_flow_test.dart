import 'dart:typed_data';
import 'dart:async';

import 'package:aqua_sense/core/app_preferences.dart';
import 'package:aqua_sense/core/app_theme.dart';
import 'package:aqua_sense/models/experimental_ai.dart';
import 'package:aqua_sense/models/telemetry.dart';
import 'package:aqua_sense/models/visual_inspection.dart';
import 'package:aqua_sense/screens/camera_screen.dart';
import 'package:aqua_sense/services/ai_inference_service.dart';
import 'package:aqua_sense/services/camera_service.dart';
import 'package:aqua_sense/services/visual_inspection_service.dart';
import 'package:aqua_sense/services/workspace_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  testWidgets(
    'Standard ESP32 capture enters image validation and AI pipeline',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 3600);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final prefs = AppPreferences(persist: false)
        ..autoSave = false
        ..camMode = Esp32CamMode.standard
        ..useEspCamByDefault = true;
      final data = WorkspaceData(
        live: Stream<List<Telemetry>>.value(const []),
        readings: Stream<List<Telemetry>>.value(const []),
        simulated: false,
      );
      final inference = _FakeInferenceService();
      final capture = _jpeg();
      var captureCalled = false;
      var factorySecured = true;
      var factoryToken = 'unset';
      await tester.pumpWidget(
        PreferencesScope(
          preferences: prefs,
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: CameraScreen(
                data: data,
                inferenceService: inference,
                thumbnailBuilder: (_) async => null,
                cameraServiceFactory:
                    (stream, control, token, {required secured, captureUrl}) {
                      factorySecured = secured;
                      factoryToken = token;
                      return _FakeCameraService(
                        stream,
                        control,
                        token,
                        capture,
                        onCapture: () => captureCalled = true,
                        secured: secured,
                        captureUrl: captureUrl,
                      );
                    },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final panel = find.text('ESP32-CAM').first;
      await tester.ensureVisible(panel);
      final captureButton = find.text('Capture & analyze');
      await tester.scrollUntilVisible(
        captureButton,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(captureButton);
      for (
        var i = 0;
        i < 100 &&
            (inference.receivedBytes == null ||
                find
                    .textContaining(
                      'model output mapping requires verification',
                    )
                    .evaluate()
                    .isEmpty);
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(factorySecured, isFalse);
      expect(factoryToken, isEmpty);
      expect(captureCalled, isTrue);
      expect(inference.receivedBytes, capture);
      expect(find.byKey(const Key('inspection-result')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('inspection-result')));
      expect(
        tester.widget<Text>(find.byKey(const Key('inspection-result'))).data,
        'Official result: Inconclusive',
      );
      expect(find.textContaining('Fixture raw model scores.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      prefs.dispose();
      data.dispose();
    },
  );

  testWidgets(
    'clear rejects late results; part switching clears predictions; navigation closes work',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 4200);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final prefs = AppPreferences(persist: false)
        ..autoSave = false
        ..camMode = Esp32CamMode.standard
        ..useEspCamByDefault = true;
      final data = WorkspaceData(
        live: const Stream<List<Telemetry>>.empty(),
        readings: const Stream<List<Telemetry>>.empty(),
      );
      final inference = _DelayedInference();
      addTearDown(prefs.dispose);
      addTearDown(data.dispose);
      await tester.pumpWidget(
        PreferencesScope(
          preferences: prefs,
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: CameraScreen(
                data: data,
                inferenceService: inference,
                thumbnailBuilder: (_) async => null,
                cameraServiceFactory:
                    (stream, control, token, {required secured, captureUrl}) =>
                        _FakeCameraService(
                          stream,
                          control,
                          token,
                          _jpeg(),
                          onCapture: () {},
                          secured: secured,
                          captureUrl: captureUrl,
                        ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> capture() async {
        final button = find.text('Capture & analyze');
        await tester.ensureVisible(button);
        // Native image isolates must start in real async time in widget tests.
        await tester.runAsync(() async {
          await tester.tap(button);
          await Future<void>.delayed(const Duration(milliseconds: 30));
        });
        for (var i = 0; i < 40 && inference.pending == null; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(inference.pending, isNotNull);
        await tester
            .pump(); // Render the running result and enabled Clear action.
      }

      Future<void> complete() async {
        inference.finish();
        for (
          var i = 0;
          i < 200 &&
              find.byKey(const Key('inspection-busy')).evaluate().isNotEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(find.byKey(const Key('inspection-busy')), findsNothing);
      }

      await capture();
      final clear = find.text('Clear');
      await tester.ensureVisible(clear);
      await tester.tap(clear);
      await tester.pump();
      await complete();
      expect(
        find.byKey(const Key('inspection-result')),
        findsNothing,
        reason: 'A late inference must not restore a cleared image.',
      );
      await capture();
      await complete();
      expect(find.text('Experimental AI prediction: Fresh'), findsOneWidget);
      expect(find.text('Official result: Inconclusive'), findsOneWidget);
      for (final width in [320.0, 768.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Completed inspection at width $width',
        );
      }
      tester.view.physicalSize = const Size(390, 4200);
      await tester.pump();
      final eyes = find.byKey(const Key('part-eyes'));
      await tester.ensureVisible(eyes);
      await tester.tap(eyes);
      await tester.pump();
      expect(find.text('Experimental AI prediction: Fresh'), findsNothing);
      await complete();
      expect(
        find.text('Experimental AI prediction: Inconclusive'),
        findsOneWidget,
      );
      expect(find.textContaining('Eyes screening not passed'), findsOneWidget);
      final gills = find.byKey(const Key('part-gills'));
      await tester.ensureVisible(gills);
      await tester.pumpAndSettle();
      await tester.ensureVisible(gills);
      await tester.tap(gills);
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      expect(inference.closed, isTrue);
      inference.finish();
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}

Uint8List _jpeg() {
  final image = img.Image(width: 200, height: 200);
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      image.setPixelRgb(x, y, (x + y) % 255, x % 255, y % 255);
    }
  }
  return Uint8List.fromList(img.encodeJpg(image));
}

class _FakeCameraService extends CameraService {
  _FakeCameraService(
    super.streamUrl,
    super.controlUrl,
    super.token,
    this.bytes, {
    required this.onCapture,
    required super.secured,
    super.captureUrl,
  });

  final Uint8List bytes;
  final VoidCallback onCapture;

  @override
  Future<void> control(String name, int value) async {}

  @override
  Stream<Uint8List> frames() => const Stream.empty();

  @override
  Future<Uint8List> capture() async {
    onCapture();
    return bytes;
  }

  @override
  void close() {}
}

class _FakeInferenceService extends AiInferenceService {
  Uint8List? receivedBytes;

  @override
  Future<VisualInspectionResult> analyze(
    VisualInspectionRequest request, {
    ExperimentalFishModel? model,
  }) async {
    receivedBytes = request.bytes;
    return VisualInspectionResult(
      part: request.part,
      width: 200,
      height: 200,
      isImageUsable: true,
      reason: 'Fixture image passed validation.',
      experimentalAi: ExperimentalAiResult(
        model: model ?? ExperimentalFishModel.gills,
        status: ExperimentalAiStatus.completed,
        message: 'Fixture raw model scores.',
        scores: const [.1, .8, .1],
      ),
    );
  }

  @override
  Future<void> dispose() async {}
}

class _DelayedInference extends AiInferenceService {
  Completer<VisualInspectionResult>? pending;
  FishPart part = FishPart.gills;
  bool closed = false;
  @override
  Future<VisualInspectionResult> analyze(
    VisualInspectionRequest request, {
    ExperimentalFishModel? model,
  }) {
    part = request.part;
    pending = Completer<VisualInspectionResult>();
    return pending!.future;
  }

  void finish() {
    final request = pending;
    pending = null;
    if (request == null || request.isCompleted) return;
    request.complete(
      VisualInspectionResult(
        part: part,
        width: 200,
        height: 200,
        isImageUsable: true,
        reason: 'Synthetic fixture',
        experimentalAi: ExperimentalAiResult(
          model: ExperimentalFishModel.forPart(part),
          status: part == FishPart.gills
              ? ExperimentalAiStatus.completed
              : ExperimentalAiStatus.modelUnavailable,
          classMappingVerified: part == FishPart.gills,
          scores: part == FishPart.gills ? [.9, .05, .05] : [],
          message: part == FishPart.gills
              ? 'Synthetic software fixture only'
              : 'Eyes screening not passed',
        ),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    closed = true;
  }
}
