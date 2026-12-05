import 'dart:async';

import 'package:aqua_sense/models/telemetry.dart';
import 'package:aqua_sense/services/sensor_monitor.dart';
import 'package:aqua_sense/services/sensor_diagnostics_repository.dart';
import 'package:aqua_sense/services/workspace_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_sensor_source.dart';

void main() {
  late FakeSensorSource source;
  late SensorMonitor monitor;
  late DateTime now;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime.now().toUtc();
    source = FakeSensorSource()..now = now;
    monitor = SensorMonitor(source, clock: () => now, autoTick: false);
  });
  tearDown(() async {
    monitor.dispose();
    await source.close();
  });

  test(
    'no data is distinct from unknown connectivity and physical offline',
    () {
      source.authorize();
      expect(monitor.state, SensorState.noData);
      expect(monitor.explanation, contains('publishing disabled'));
      source.connected.add(false);
      expect(monitor.state, SensorState.unknown);
      expect(monitor.explanation, contains('ESP32 connectivity is unknown'));
      expect(monitor.state, isNot(SensorState.offline));
      expect(monitor.state, isNot(SensorState.standby));
    },
  );

  test(
    'fish online, diagnostic active, stale and STOP ambiguity use timestamps',
    () {
      source.fishValue = {'sensor1': fishSnapshot(now)};
      source.authorize();
      expect(monitor.state, SensorState.online);
      now = now.add(const Duration(seconds: 1));
      source.diagnosticValue = {'sensor1': diagnosticSnapshot(now)};
      source.publish();
      expect(monitor.state, SensorState.diagnostic);
      expect(monitor.fish!.ph, 6.5);
      now = now.add(const Duration(seconds: 29));
      expect(monitor.state, SensorState.diagnostic);
      now = now.add(const Duration(seconds: 1));
      expect(monitor.state, SensorState.stale);
      expect(monitor.explanation, contains('STOP'));
      expect(monitor.state, isNot(SensorState.offline));
    },
  );

  test(
    'monitor toggle cancels feed subscriptions and resumes cached data as stale',
    () async {
      source.diagnosticValue = {'sensor1': diagnosticSnapshot(now)};
      source.authorize();
      expect(source.fish.hasListener, isTrue);
      expect(source.diagnostics.hasListener, isTrue);
      monitor.setEnabled(false);
      await Future<void>.delayed(Duration.zero);
      expect(source.fish.hasListener, isFalse);
      expect(source.diagnostics.hasListener, isFalse);
      expect(source.connected.hasListener, isFalse);
      expect(source.offset.hasListener, isFalse);
      expect(source.auth.hasListener, isTrue);
      expect(monitor.fish, isNull);
      expect(monitor.diagnostic, isNull);
      now = now.add(const Duration(seconds: 31));
      monitor.setEnabled(true);
      source.connected.add(true);
      source.publish();
      expect(monitor.state, SensorState.stale);
    },
  );

  test(
    'permission errors clear data; refresh recovers without claiming device connection',
    () {
      source.fishValue = {'sensor1': fishSnapshot(now)};
      source.authorize();
      source.fish.addError(const DiagnosticPermissionException());
      expect(monitor.state, SensorState.error);
      expect(monitor.fish, isNull);
      expect(monitor.error, contains('permission denied'));
      monitor.refresh();
      source.connected.add(true);
      source.publish();
      expect(monitor.state, SensorState.online);
    },
  );

  test(
    'invalid identity, diagnostic contamination and future data are rejected',
    () {
      source.authorize();
      for (final row in [
        fishSnapshot(now, id: 'forged'),
        diagnosticSnapshot(now),
        fishSnapshot(now.add(const Duration(minutes: 1))),
        {...fishSnapshot(now), 'ph': double.nan},
      ]) {
        source.fish.add({'sensor1': row});
        expect(monitor.state, SensorState.error);
        expect(monitor.fish, isNull);
      }
      source.fish.add({'sensor1': fishSnapshot(now)});
      expect(monitor.state, SensorState.online);
    },
  );

  test('device selection isolates snapshots and rejects arbitrary IDs', () {
    source.fishValue = {
      'sensor1': fishSnapshot(now),
      'sensor2': fishSnapshot(now, id: 'sensor2'),
    };
    source.authorize();
    expect(monitor.selectedDevice, isNull);
    monitor.selectDevice('sensor2');
    expect(monitor.fish!.deviceId, 'sensor2');
    monitor.selectDevice('unauthorized');
    expect(monitor.selectedDevice, 'sensor2');
  });

  test(
    'consumer gets fish-only subscription and role revocation clears feeds',
    () async {
      source.authorize(diagnosticAccess: false);
      expect(source.fish.hasListener, isTrue);
      expect(source.diagnostics.hasListener, isFalse);
      source.auth.add(const SensorAccess('inspector', false, false));
      await Future<void>.delayed(Duration.zero);
      expect(source.fish.hasListener, isFalse);
      expect(monitor.devices, isEmpty);
      expect(monitor.state, SensorState.error);
    },
  );

  test('claims enforce verified human roles and app_role precedence', () {
    for (final claims in [
      {'app_role': 'ph_device', 'role': 'admin'},
      {'app_role': 'admin', 'role': 'camera_device'},
      {'role': 'authenticated'},
    ]) {
      expect(SensorAccess.claims('u', true, claims).fish, isFalse);
    }
    expect(SensorAccess.claims('u', false, {'role': 'admin'}).fish, isFalse);
    final consumer = SensorAccess.claims('u', true, {
      'app_role': 'consumer',
      'role': 'admin',
    });
    expect(consumer.fish, isTrue);
    expect(consumer.diagnostics, isFalse);
    expect(
      SensorAccess.claims('u', true, {
        'app_role': 'inspector',
        'role': 'authenticated',
      }).diagnostics,
      isTrue,
    );
  });

  test('failed live listeners recover automatically after backoff', () {
    source.fishValue = {'sensor1': fishSnapshot(now)};
    source.authorize();
    source.fish.addError(StateError('temporary transport failure'));
    expect(monitor.state, SensorState.error);
    now = now.add(const Duration(seconds: 1));
    monitor.tick();
    expect(source.fish.hasListener, isFalse);
    now = now.add(const Duration(seconds: 1));
    monitor.tick();
    expect(source.fish.hasListener, isTrue);
    source.connected.add(true);
    source.publish();
    expect(monitor.state, SensorState.online);
    expect(monitor.fish!.ph, 6.5);
  });

  test('automatic listener recovery never overrides a monitoring pause', () {
    source.authorize();
    source.fish.addError(StateError('temporary transport failure'));
    monitor.setEnabled(false);
    now = now.add(const Duration(minutes: 2));
    monitor.tick();
    source.authorize();
    expect(monitor.enabled, isFalse);
    expect(source.fish.hasListener, isFalse);
    expect(source.connected.hasListener, isFalse);
    expect(monitor.fish, isNull);
  });

  test('same-role token refresh repairs a denied listener automatically', () {
    source.fishValue = {'sensor1': fishSnapshot(now)};
    source.authorize();
    source.fish.addError(const DiagnosticPermissionException());
    expect(monitor.state, SensorState.error);
    source.authorize();
    expect(monitor.state, SensorState.online);
    expect(monitor.error, isNull);
  });

  test(
    'repeated failed subscriptions back off and revocation cancels retry',
    () {
      source.authorize();
      source.fish.addError(StateError('first failure'));
      now = now.add(const Duration(seconds: 2));
      monitor.tick();
      source.fish.addError(StateError('second failure before ready'));
      now = now.add(const Duration(seconds: 2));
      monitor.tick();
      expect(source.fish.hasListener, isFalse);
      now = now.add(const Duration(seconds: 2));
      monitor.tick();
      expect(source.fish.hasListener, isTrue);
      source.fish.addError(StateError('third failure'));
      source.auth.add(const SensorAccess('inspector', false, false));
      now = now.add(const Duration(minutes: 1));
      monitor.tick();
      expect(source.fish.hasListener, isFalse);
      expect(monitor.access.fish, isFalse);
    },
  );

  test(
    'connection test reports auth database and separate timestamps',
    () async {
      source.diagnosticValue = {'sensor1': diagnosticSnapshot(now)};
      source.authorize();
      await monitor.testConnection();
      expect(source.probes, 1);
      expect(monitor.testResult, contains('DIAGNOSTIC ACTIVE'));
      expect(monitor.testResult, contains('Fish timestamp: Unavailable'));
      expect(
        monitor.testResult,
        contains('Device heartbeat, Wi-Fi and device authentication: Unknown'),
      );
      monitor.setEnabled(false);
      await monitor.testConnection();
      expect(source.probes, 1);
    },
  );

  test(
    'connection test errors are sanitized and invalidated on disable',
    () async {
      source.authorize();
      source.probeError = StateError('password=secret-token');
      await monitor.testConnection();
      expect(monitor.testResult, isNot(contains('secret-token')));
      source.probeError = null;
      source.pendingProbe = Completer<SensorSnapshot>();
      final test = monitor.testConnection();
      monitor.setEnabled(false);
      source.pendingProbe!.complete(SensorSnapshot(null, null, now));
      await test;
      expect(monitor.testResult, isNull);
    },
  );

  test(
    'a failed probe for the previous device cannot overwrite the selected device',
    () async {
      source.fishValue = {
        'sensor1': fishSnapshot(now),
        'sensor2': fishSnapshot(now, id: 'sensor2'),
      };
      source.authorize();
      monitor.selectDevice('sensor1');
      source.pendingProbe = Completer<SensorSnapshot>();
      final probe = monitor.testConnection();
      monitor.selectDevice('sensor2');
      source.pendingProbe!.completeError(StateError('Previous device failed'));
      await probe;
      expect(monitor.selectedDevice, 'sensor2');
      expect(monitor.state, SensorState.online);
      expect(monitor.error, isNull);
      expect(monitor.testResult, isNull);
    },
  );

  test(
    'workspace history and analytics include real fish updates only',
    () async {
      final data = WorkspaceData(
        live: const Stream.empty(),
        readings: Stream.value(<Telemetry>[]),
        sensorMonitor: monitor,
      );
      source.diagnosticValue = {'sensor1': diagnosticSnapshot(now)};
      source.authorize();
      expect(data.latest, isNull);
      expect(data.readings, isEmpty);
      source.diagnosticValue = null;
      source.fishValue = {'sensor1': fishSnapshot(now)};
      source.publish();
      expect(data.latest!.ph, 6.5);
      expect(data.readings, hasLength(1));
      source.publish();
      expect(data.readings, hasLength(1));
      // Workspace owns the monitor; avoid disposing twice in tearDown.
      data.dispose();
      monitor = SensorMonitor(source, autoTick: false);
      await Future<void>.delayed(Duration.zero);
    },
  );
}
