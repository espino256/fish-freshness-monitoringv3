import 'package:aqua_sense/core/app_palette.dart';
import 'package:aqua_sense/models/telemetry.dart';
import 'package:aqua_sense/screens/dashboard_screen.dart';
import 'package:aqua_sense/services/sensor_monitor.dart';
import 'package:aqua_sense/services/workspace_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_sensor_source.dart';

void main() {
  late FakeSensorSource source;
  late SensorMonitor monitor;
  late WorkspaceData data;
  late DateTime now;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime.now().toUtc();
    source = FakeSensorSource()..now = now;
    monitor = SensorMonitor(source, clock: () => now, autoTick: false);
    data = WorkspaceData(
      live: const Stream<List<Telemetry>>.empty(),
      readings: Stream.value(const <Telemetry>[]),
      sensorMonitor: monitor,
    );
  });

  tearDown(() async {
    data.dispose();
    await source.close();
  });

  Future<void> showDashboard(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: workspaceTheme(Brightness.light),
        home: Scaffold(body: DashboardScreen(data: data)),
      ),
    );
    await tester.pump();
  }

  String? value(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('sensor-ph-value'))).data;

  testWidgets('Dashboard follows consecutive live pH events without refresh', (
    tester,
  ) async {
    source.authorize(diagnosticAccess: false);
    await showDashboard(tester);
    expect(value(tester), 'pH N/A');
    source.fish.add({'sensor1': fishSnapshot(now)});
    await tester.pump();
    expect(value(tester), 'pH 6.50');
    source.fish.add({
      'sensor1': {...fishSnapshot(now), 'ph': 6.73},
    });
    await tester.pump();
    expect(value(tester), 'pH 6.73');
    expect(find.text('ONLINE'), findsOneWidget);

    data.setMonitoringEnabled(false);
    now = now.add(const Duration(minutes: 1));
    monitor.tick();
    source.authorize(diagnosticAccess: false);
    await tester.pump();
    expect(value(tester), 'pH N/A');
    expect(source.fish.hasListener, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Dashboard uses server time and keeps diagnostics out of fish pH',
    (tester) async {
      final serverNow = now.add(const Duration(minutes: 5));
      source.authorize();
      source.offset.add(const Duration(minutes: 5).inMilliseconds);
      source.fish.add({'sensor1': fishSnapshot(serverNow)});
      await showDashboard(tester);
      expect(value(tester), 'pH 6.50');
      expect(find.text('ONLINE'), findsOneWidget);
      expect(find.text('Stale'), findsNothing);

      now = now.add(const Duration(seconds: 1));
      source.diagnostics.add({
        'sensor1': diagnosticSnapshot(
          serverNow.add(const Duration(seconds: 1)),
        ),
      });
      await tester.pump();
      expect(find.text('DIAGNOSTIC ACTIVE'), findsNWidgets(2));
      expect(value(tester), 'pH 6.50');
      expect(find.text('pH 7.05'), findsNothing);
      expect(data.currentFish, isNull);

      now = now.add(const Duration(seconds: 32));
      monitor.tick();
      await tester.pump();
      expect(find.text('STALE'), findsNWidgets(2));
      expect(data.currentFish, isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
