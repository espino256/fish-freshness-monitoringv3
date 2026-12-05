import 'dart:async';
import 'package:aqua_sense/core/app_palette.dart';
import 'package:aqua_sense/core/app_preferences.dart';
import 'package:aqua_sense/models/telemetry.dart';
import 'package:aqua_sense/services/sensor_monitor.dart';
import 'package:aqua_sense/services/workspace_data.dart';
import 'package:aqua_sense/widgets/sensor_management_panel.dart';
import 'package:aqua_sense/widgets/aqua_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/fake_sensor_source.dart';

void main() {
  late FakeSensorSource source;
  late SensorMonitor monitor;
  late WorkspaceData data;
  late AppPreferences prefs;
  int listens = 0, cancels = 0;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    source = FakeSensorSource();
    monitor = SensorMonitor(source, autoTick: false);
    prefs = AppPreferences(persist: false);
    listens = cancels = 0;
    data = WorkspaceData(
      live: const Stream.empty(),
      readings: Stream<List<Telemetry>>.multi((s) {
        listens++;
        s.add([]);
        s.onCancel = () => cancels++;
      }),
      sensorMonitor: monitor,
    );
    source.authorize();
  });
  tearDown(() async {
    data.dispose();
    prefs.dispose();
    await source.close();
  });

  Future<void> showPanel(
    WidgetTester tester, {
    double width = 390,
    bool dark = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      PreferencesScope(
        preferences: prefs,
        child: MaterialApp(
          theme: workspaceTheme(dark ? Brightness.dark : Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SensorManagementPanel(data: data, preferences: prefs),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'monitoring switch cancels live and historical sensor subscriptions',
    (tester) async {
      await showPanel(tester);
      expect(listens, 1);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(prefs.liveSensor, isFalse);
      expect(data.monitoringEnabled, isFalse);
      expect(source.fish.hasListener, isFalse);
      expect(source.diagnostics.hasListener, isFalse);
      expect(cancels, 1);
      expect(find.text('MONITORING PAUSED'), findsOneWidget);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(source.fish.hasListener, isTrue);
      expect(listens, 2);
    },
  );

  testWidgets('connection test and instructions controls are functional', (
    tester,
  ) async {
    source.diagnosticValue = {'sensor1': diagnosticSnapshot(source.now)};
    source.publish();
    await showPanel(tester);
    final testButton = find.text('Test sensor connection');
    await tester.ensureVisible(testButton);
    await tester.pumpAndSettle();
    await tester.tap(testButton);
    await tester.pumpAndSettle();
    expect(source.probes, 1);
    expect(
      find.textContaining(
        'Application authentication and authorized database read passed.',
      ),
      findsOneWidget,
    );
    final help = find.text('Measurement instructions');
    await tester.ensureVisible(help);
    await tester.pumpAndSettle();
    await tester.tap(help);
    await tester.pumpAndSettle();
    expect(find.text('pH measurement instructions'), findsOneWidget);
    expect(
      find.textContaining('Never use these commands with water or buffers'),
      findsOneWidget,
    );
  });

  testWidgets(
    'device selection and refresh controls replace the selected feed',
    (tester) async {
      source.fishValue = {
        'sensor1': fishSnapshot(source.now),
        'sensor2': fishSnapshot(source.now, id: 'sensor2'),
      };
      source.publish();
      await showPanel(tester);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('sensor2').last);
      await tester.pumpAndSettle();
      expect(monitor.selectedDevice, 'sensor2');
      final refresh = find.text('Refresh pH feed');
      await tester.ensureVisible(refresh);
      await tester.pumpAndSettle();
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(listens, 2);
      expect(cancels, 1);
      expect(monitor.fish, isNull);
      source.connected.add(true);
      source.publish();
      await tester.pumpAndSettle();
      expect(monitor.fish!.deviceId, 'sensor2');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'diagnostics control requires authorized access and enabled monitoring',
    (tester) async {
      await showPanel(tester);
      AquaButton diagnosticsButton() => tester.widget<AquaButton>(
        find.widgetWithText(AquaButton, 'Sensor Diagnostics'),
      );
      expect(diagnosticsButton().onPressed, isNotNull);
      source.authorize(diagnosticAccess: false);
      await tester.pumpAndSettle();
      expect(diagnosticsButton().onPressed, isNull);
      source.authorize();
      data.setMonitoringEnabled(false);
      await tester.pumpAndSettle();
      expect(diagnosticsButton().onPressed, isNull);
    },
  );

  testWidgets(
    'expanded hardware details fit mobile tablet desktop and dark themes',
    (tester) async {
      for (final width in [280.0, 320.0, 540.0, 768.0, 1280.0, 1920.0]) {
        await showPanel(
          tester,
          width: width,
          dark: width == 320 || width == 1280,
        );
        await tester.tap(find.text('Device details & diagnostics'));
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Expanded sensor panel at $width',
        );
        expect(
          find.text(
            'Unknown — no heartbeat; stale data does not prove power loss',
          ),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
