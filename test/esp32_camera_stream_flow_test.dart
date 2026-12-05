import 'dart:async';
import 'dart:typed_data';

import 'package:aqua_sense/core/app_preferences.dart';
import 'package:aqua_sense/core/app_theme.dart';
import 'package:aqua_sense/models/telemetry.dart';
import 'package:aqua_sense/screens/camera_screen.dart';
import 'package:aqua_sense/services/camera_service.dart';
import 'package:aqua_sense/services/workspace_data.dart';
import 'package:aqua_sense/widgets/camera_web_stream.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  late AppPreferences preferences;
  late WorkspaceData data;
  final services = <_FakeStreamCameraService>[];
  var standard = <bool>[];
  var tokens = <String>[];

  setUp(() {
    services.clear();
    standard = [];
    tokens = [];
    preferences = AppPreferences(persist: false)
      ..camMode = Esp32CamMode.standard
      ..useEspCamByDefault = true;
    data = WorkspaceData(
      live: Stream<List<Telemetry>>.value(const []),
      readings: Stream<List<Telemetry>>.value(const []),
      simulated: false,
    );
  });

  tearDown(() {
    preferences.dispose();
    data.dispose();
  });

  Future<void> showCamera(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 2600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      PreferencesScope(
        preferences: preferences,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: CameraScreen(
              data: data,
              cameraServiceFactory:
                  (stream, control, token, {required secured, captureUrl}) {
                    standard.add(!secured);
                    tokens.add(token);
                    final service = _FakeStreamCameraService(
                      stream,
                      control,
                      token,
                      secured: secured,
                      captureUrl: captureUrl,
                    );
                    services.add(service);
                    return service;
                  },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('connect waits for a frame; disconnect and refresh clean up', (
    tester,
  ) async {
    await showCamera(tester);
    await tester.tap(find.text('Connect stream'));
    await tester.pumpAndSettle();

    expect(standard, [true]);
    expect(tokens, ['']);
    expect(services.single.controlCalls, 0);
    expect(find.textContaining('Preview Connecting'), findsOneWidget);

    if (kIsWeb) {
      // Web uses the browser image preview, rather than CameraService.frames.
      tester
          .widget<CameraWebStreamPreview>(find.byType(CameraWebStreamPreview))
          .onFirstFrame();
    } else {
      services.single.framesController.add(_jpeg());
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('Preview Live'), findsOneWidget);
    expect(find.text('Disconnect stream'), findsOneWidget);

    await tester.tap(find.text('Disconnect stream'));
    await tester.pumpAndSettle();
    expect(services.first.closed, isTrue);
    expect(find.textContaining('Preview Disconnected'), findsWidgets);

    // Steps now sit above the photo, so the ESP32 card is further down.
    await tester.ensureVisible(find.text('Refresh camera'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refresh camera'));
    await tester.pumpAndSettle();
    expect(services, hasLength(2));
    expect(services.last.closed, isFalse);
    expect(find.textContaining('Preview Connecting'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(services.last.closed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stream failure falls back to labeled validated snapshots', (
    tester,
  ) async {
    await showCamera(tester);
    await tester.tap(find.text('Connect stream'));
    await tester.pumpAndSettle();
    final service = services.single;
    if (kIsWeb) {
      tester
          .widget<CameraWebStreamPreview>(find.byType(CameraWebStreamPreview))
          .onError(StateError('Browser stream failed'));
    } else {
      service.framesController.addError(StateError('HTTP 500'));
    }
    await tester.pumpAndSettle();

    expect(service.captureCalls, 1);
    expect(find.textContaining('Snapshot Preview (not live)'), findsOneWidget);
    expect(find.textContaining('not continuous live video'), findsOneWidget);
    expect(find.text('Disconnect stream'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(service.closed, isTrue);
  });

  testWidgets('snapshot availability does not claim that preview is live', (
    tester,
  ) async {
    await showCamera(tester);
    await tester.ensureVisible(find.text('Test connection'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();

    expect(services.single.captureCalls, 1);
    expect(services.single.closed, isTrue);
    expect(
      find.textContaining('Camera Online · Preview Disconnected'),
      findsWidgets,
    );
    expect(find.textContaining('Preview Live'), findsNothing);
    expect(tester.takeException(), isNull);
  });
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

class _FakeStreamCameraService extends CameraService {
  _FakeStreamCameraService(
    super.streamUrl,
    super.controlUrl,
    super.token, {
    required super.secured,
    super.captureUrl,
  });

  final framesController = StreamController<Uint8List>();
  int controlCalls = 0;
  int captureCalls = 0;
  bool closed = false;

  @override
  Future<void> control(String name, int value) async {
    controlCalls++;
  }

  @override
  Stream<Uint8List> frames() => framesController.stream;

  @override
  Future<Uint8List> capture() async {
    captureCalls++;
    return _jpeg();
  }

  @override
  void close() {
    closed = true;
    if (!framesController.isClosed) unawaited(framesController.close());
  }
}
