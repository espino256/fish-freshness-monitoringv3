import 'package:aqua_sense/core/app_preferences.dart';
import 'package:aqua_sense/core/app_theme.dart';
import 'package:aqua_sense/models/telemetry.dart';
import 'package:aqua_sense/screens/settings_screen.dart';
import 'package:aqua_sense/services/camera_service.dart';
import 'package:aqua_sense/services/workspace_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppPreferences prefs;
  late WorkspaceData data;
  late List<(bool, String)> calls;

  setUp(() {
    prefs = AppPreferences(persist: false);
    data = WorkspaceData(
      live: Stream<List<Telemetry>>.value(const []),
      readings: Stream<List<Telemetry>>.value(const []),
      simulated: true,
    );
    calls = [];
  });

  tearDown(() {
    prefs.dispose();
    data.dispose();
  });

  Future<void> showSettings(WidgetTester tester, {double width = 320}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 2600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      PreferencesScope(
        preferences: prefs,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SettingsScreen(
              data: data,
              onRefresh: () {},
              onRetryCloud: () {},
              role: 'inspector',
              cameraServiceFactory:
                  (stream, control, token, {required secured, captureUrl}) {
                    calls.add((secured, token));
                    return _FakeCameraService(
                      stream,
                      control,
                      token,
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
    final deviceSection = find.text('Devices & Sensors').first;
    await tester.ensureVisible(deviceSection);
    await tester.pumpAndSettle();
    await tester.tap(deviceSection);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Standard mode is selectable, passwordless, and testable on narrow layout',
    (tester) async {
      await showSettings(tester, width: 280);
      final cameraMode = find.byKey(const ValueKey('camera-mode-secured'));
      await tester.ensureVisible(cameraMode);
      await tester.tap(cameraMode);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Standard Arduino CameraWebServer (Local Only)').last,
      );
      await tester.pumpAndSettle();

      expect(prefs.camMode, Esp32CamMode.standard);
      expect(
        find.textContaining('anyone on the same LAN may view or control it'),
        findsOneWidget,
      );
      expect(find.text('Camera password'), findsNothing);

      final testButton = find.text('Test camera connection');
      await tester.ensureVisible(testButton);
      await tester.tap(testButton);
      await tester.pumpAndSettle();
      expect(calls, [(false, '')]);
      expect(find.text('Online'), findsOneWidget);
      final layoutError = tester.takeException();
      expect(layoutError, isNull, reason: layoutError?.toStringDeep());

      await tester.enterText(
        find.byKey(const ValueKey('stream-url')),
        'http://192.168.1.12:81',
      );
      await tester.pumpAndSettle();
      expect(find.text('Online'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Secured mode still prompts for a password and uses authentication',
    (tester) async {
      await showSettings(tester);
      expect(prefs.camMode, Esp32CamMode.secured);
      expect(find.textContaining('HTTP Basic authentication'), findsOneWidget);
      final testButton = find.text('Test camera connection');
      await tester.ensureVisible(testButton);
      await tester.tap(testButton);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(
        find.byType(TextField).last,
        'camera-password-long-enough',
      );
      await tester.tap(find.text('Test').last);
      await tester.pumpAndSettle();
      expect(calls, [(true, 'camera-password-long-enough')]);
      expect(find.text('Online'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('ESP32 settings fit narrow, mobile, tablet and desktop widths', (
    tester,
  ) async {
    for (final width in [280.0, 320.0, 540.0, 768.0, 1280.0, 1920.0]) {
      await showSettings(tester, width: width);
      expect(
        tester.takeException(),
        isNull,
        reason: 'ESP32-CAM settings overflowed at width $width',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}

class _FakeCameraService extends CameraService {
  _FakeCameraService(
    super.streamUrl,
    super.controlUrl,
    super.token, {
    required super.secured,
    super.captureUrl,
  });

  @override
  Future<void> testConnection() async {}

  @override
  void close() {}
}
