import 'dart:async';
import 'package:aqua_sense/core/app_theme.dart';
import 'package:aqua_sense/models/telemetry.dart';
import 'package:aqua_sense/models/inspection_entry.dart';
import 'package:aqua_sense/services/local_history_store.dart';
import 'package:aqua_sense/services/sensor_monitor.dart';
import 'package:aqua_sense/services/workspace_data.dart';
import 'package:aqua_sense/widgets/record_ph_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_sensor_source.dart';

void main() {
  late FakeSensorSource source;
  late SensorMonitor monitor;
  late WorkspaceData data;
  late DateTime now;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    now = DateTime.fromMillisecondsSinceEpoch(
      DateTime.now().millisecondsSinceEpoch,
      isUtc: true,
    );
    source = FakeSensorSource()..now = now;
    monitor = SensorMonitor(source, clock: () => now, autoTick: false);
    data = WorkspaceData(
      live: const Stream.empty(),
      readings: Stream<List<Telemetry>>.multi((s) => s.add([])),
      sensorMonitor: monitor,
    );
    source.authorize();
    await Future<void>.delayed(Duration.zero);
  });
  tearDown(() async {
    data.dispose();
    await source.close();
  });

  Future<SaveOutcome> saveLive() => data.savePh(
    ph: 6.5,
    status: 'MODERATE',
    fishId: 'FISH001',
    source: 'ESP32 DevKit V1',
    liveReading: monitor.fish,
  );

  test(
    'stable live recording retains provenance and rejects repeat submission',
    () async {
      source.fishValue = {'sensor1': fishSnapshot(now)};
      source.publish();
      final first = saveLive();
      await expectLater(saveLive(), throwsStateError);
      await first;
      expect(data.confirmedPh, hasLength(1));
      final record = data.confirmedPh.single;
      expect(record.source, 'ESP32 DevKit V1');
      expect(record.fishOrSessionId, 'FISH001');
      expect(record.deviceId, 'sensor1');
      expect(record.capturedAt, now);
      await expectLater(saveLive(), throwsStateError);
    },
  );

  test(
    'a fish reading that expires while local storage loads is rejected',
    () async {
      data.dispose();
      monitor = SensorMonitor(source, clock: () => now, autoTick: false);
      final loaded = Completer<List<InspectionEntry>>();
      data = WorkspaceData(
        live: const Stream.empty(),
        readings: const Stream.empty(),
        sensorMonitor: monitor,
        localStore: _DelayedHistoryStore(loaded.future),
      );
      source.fishValue = {'sensor1': fishSnapshot(now)};
      source.authorize();
      final save = saveLive();
      now = now.add(const Duration(seconds: 21));
      loaded.complete([]);
      await expectLater(save, throwsStateError);
      expect(data.confirmedPh, isEmpty);
    },
  );

  test(
    'a recent historical record alone cannot qualify as Live ESP32',
    () async {
      final historical = WorkspaceData(
        live: const Stream.empty(),
        readings: Stream.value([Telemetry.parse('stored', fishSnapshot(now))]),
      );
      addTearDown(historical.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(historical.latest, isNotNull);
      expect(historical.currentFish, isNull);
    },
  );

  test(
    'live rejects no data, unstable, legacy, diagnostic, stale and disabled',
    () async {
      await expectLater(saveLive(), throwsStateError);
      source.fishValue = {'sensor1': fishSnapshot(now, stable: false)};
      source.publish();
      await expectLater(saveLive(), throwsStateError);
      final legacy = fishSnapshot(now)
        ..remove('mode')
        ..remove('stable');
      source.fishValue = {'sensor1': legacy};
      source.publish();
      expect(data.latest, isNotNull);
      await expectLater(saveLive(), throwsStateError);
      source.fishValue = null;
      source.diagnosticValue = {'sensor1': diagnosticSnapshot(now)};
      source.publish();
      await expectLater(saveLive(), throwsStateError);
      source.diagnosticValue = null;
      source.fishValue = {'sensor1': fishSnapshot(now)};
      source.publish();
      now = now.add(const Duration(seconds: 21));
      await expectLater(saveLive(), throwsStateError);
      data.setMonitoringEnabled(false);
      await expectLater(saveLive(), throwsStateError);
      expect(data.confirmedPh, isEmpty);
    },
  );

  test(
    'manual validation uses the same fish identifier format as visual inspections',
    () async {
      for (final id in ['', 'bad/id', 'fish#1', 'x' * 101]) {
        await expectLater(
          data.savePh(
            ph: 6.2,
            status: 'FRESH',
            fishId: id,
            source: 'Manual Entry',
          ),
          throwsArgumentError,
        );
      }
      for (final ph in [double.nan, -1.0, 14.1]) {
        await expectLater(
          data.savePh(
            ph: ph,
            status: 'FRESH',
            fishId: 'F1',
            source: 'Manual Entry',
          ),
          throwsArgumentError,
        );
      }
      await data.savePh(
        ph: 6.2,
        status: 'FRESH',
        fishId: ' Fish-1_A.2 ',
        source: 'Manual Entry',
      );
      expect(data.confirmedPh.single.fishOrSessionId, 'Fish-1_A.2');
      expect(data.confirmedPh.single.source, 'Manual Entry');
      expect(data.confirmedPh.single.capturedAt, isNull);
    },
  );

  testWidgets(
    'dialog validates live availability and records an actual manual entry once',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showRecordPhDialog(context, data),
                child: const Text('Record'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Record'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save measurement'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the fish / session ID.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'FISH001');
      await tester.tap(find.text('Save measurement'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Live ESP32 requires current'),
        findsOneWidget,
      );
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '6.42');
      await tester.tap(find.text('Save measurement'));
      await tester.tap(find.text('Save measurement'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pumpAndSettle();
      expect(data.confirmedPh, hasLength(1));
      expect(data.confirmedPh.single.ph, 6.42);
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'open live dialog updates when fish data arrives and becomes ineligible',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showRecordPhDialog(context, data),
                child: const Text('Record'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Record'));
      await tester.pumpAndSettle();
      expect(
        find.text('No eligible stable fish reading available'),
        findsOneWidget,
      );
      source.fishValue = {'sensor1': fishSnapshot(now)};
      source.publish();
      await tester.pump();
      expect(find.text('Live pH 6.50'), findsOneWidget);
      now = now.add(const Duration(seconds: 21));
      monitor.tick();
      await tester.pump();
      expect(
        find.text('No eligible stable fish reading available'),
        findsOneWidget,
      );
    },
  );
}

class _DelayedHistoryStore extends LocalHistoryStore {
  _DelayedHistoryStore(this.loaded);
  final Future<List<InspectionEntry>> loaded;
  @override
  Future<List<InspectionEntry>> loadInspections() => loaded;
}
