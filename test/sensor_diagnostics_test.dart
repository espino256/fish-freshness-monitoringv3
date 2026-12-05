import 'dart:async';
import 'package:aqua_sense/models/sensor_diagnostic.dart';
import 'package:aqua_sense/services/sensor_diagnostics_controller.dart';
import 'package:aqua_sense/services/sensor_diagnostics_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class DiagnosticFake extends SensorDiagnosticsSource {
  final access = StreamController<DiagnosticAccess>.broadcast(sync: true);
  final connected = StreamController<bool>.broadcast(sync: true);
  final offset = StreamController<int>.broadcast(sync: true);
  final devices = StreamController<List<String>>.broadcast(sync: true);
  final records = <String, StreamController<Object?>>{};
  @override
  Stream<DiagnosticAccess> watchAccess() => access.stream;
  @override
  Stream<bool> watchConnected() => connected.stream;
  @override
  Stream<int> watchServerOffset() => offset.stream;
  @override
  Stream<List<String>> watchDevices() => devices.stream;
  @override
  Stream<Object?> watchDevice(String uid) => record(uid).stream;
  StreamController<Object?> record(String uid) => records.putIfAbsent(
    uid,
    () => StreamController<Object?>.broadcast(sync: true),
  );
  Future<void> close() async {
    await access.close();
    await connected.close();
    await offset.close();
    await devices.close();
    for (final record in records.values) {
      await record.close();
    }
  }

  void authorize([String uid = 'inspector']) {
    access.add(DiagnosticAccess(uid, true));
    connected.add(true);
    devices.add(['sensor1', 'sensor2']);
  }
}

Map<String, Object?> diagnosticPayload(
  DateTime now, {
  String uid = 'sensor1',
  String medium = 'WATER',
  double ph = 6.2,
}) => {
  'deviceId': uid,
  'ph': ph,
  'adcRaw': 2030.5,
  'measuredVoltage': 1.65,
  'timestamp': now.millisecondsSinceEpoch,
  'medium': medium,
  'stable': true,
  'extrapolated': ph < 4 || ph > 7,
  'mode': 'SENSOR_TEST',
};

void main() {
  final initial = DateTime.utc(2026, 11, 29, 10);
  test(
    'strict parsing preserves measured ADC, volts and mV without classification',
    () {
      final d = SensorDiagnostic.parse(
        'sensor1',
        diagnosticPayload(initial),
        initial,
      );
      expect(d.millivolts, 1650);
      expect(d.adcRaw, 2030.5);
      expect(d.stable, true);
      expect(d.isStale(initial.add(const Duration(seconds: 30))), true);
    },
  );
  test(
    'reject missing, malformed, future, inconsistent and unknown fields',
    () {
      final good = diagnosticPayload(initial);
      for (final field in good.keys) {
        final missing = {...good}..remove(field);
        expect(
          () => SensorDiagnostic.parse('sensor1', missing, initial),
          throwsFormatException,
          reason: field,
        );
      }
      for (final patch in <Map<String, Object?>>[
        {'deviceId': 'sensor2'},
        {'ph': double.nan},
        {'ph': 14.1},
        {'ph': -1},
        {'adcRaw': 0},
        {'adcRaw': 4095},
        {'measuredVoltage': 3300},
        {'timestamp': initial.millisecondsSinceEpoch + 1},
        {'timestamp': 0},
        {'timestamp': 1.5},
        {'medium': 'FISH'},
        {'stable': false},
        {'stable': 1},
        {'mode': 'LIVE'},
        {'extrapolated': true},
        {'extra': 'forbidden'},
        {'ph': '6.2'},
      ]) {
        expect(
          () => SensorDiagnostic.parse('sensor1', {...good, ...patch}, initial),
          throwsFormatException,
          reason: '$patch',
        );
      }
      for (final ph in [0.0, 3.99, 4.0, 7.0, 7.01, 14.0]) {
        expect(
          SensorDiagnostic.parse(
            'sensor1',
            diagnosticPayload(initial, ph: ph),
            initial,
          ).ph,
          ph,
        );
      }
    },
  );
  test(
    'verified human access mirrors app_role precedence and device conflicts',
    () {
      for (final role in ['inspector', 'admin']) {
        expect(DiagnosticAccess.permits(true, {'role': role}), true);
        expect(
          DiagnosticAccess.permits(true, {
            'app_role': role,
            'role': 'authenticated',
          }),
          true,
        );
        expect(DiagnosticAccess.permits(false, {'role': role}), false);
        expect(
          DiagnosticAccess.permits(true, {
            'app_role': role,
            'role': 'ph_device',
          }),
          false,
        );
      }
      for (final role in [
        'consumer',
        'vendor',
        'ph_device',
        'camera_device',
        'guest',
      ]) {
        expect(
          DiagnosticAccess.permits(true, {'app_role': role, 'role': 'admin'}),
          false,
        );
      }
    },
  );

  late DiagnosticFake source;
  late SensorDiagnosticsController c;
  late DateTime now;
  setUp(() {
    source = DiagnosticFake();
    now = initial;
    c = SensorDiagnosticsController(source, clock: () => now, autoTick: false);
  });
  tearDown(() async {
    c.dispose();
    await source.close();
  });

  test('unauthorized source does not subscribe to sensor data', () {
    expect(c.state, DiagnosticState.denied);
    expect(source.devices.hasListener, false);
    source.access.add(const DiagnosticAccess('consumer', false));
    expect(source.devices.hasListener, false);
  });
  test(
    'actual updates become stale at 30 seconds and duplicates cannot refresh',
    () {
      source.authorize();
      final payload = diagnosticPayload(now);
      source.record('sensor1').add(payload);
      expect(c.current?.ph, 6.2);
      expect(c.chart.length, 1);
      now = now.add(const Duration(seconds: 29));
      c.tick();
      expect(c.current, isNotNull);
      source.record('sensor1').add(payload);
      expect(c.chart.length, 1);
      now = now.add(const Duration(seconds: 1));
      c.tick();
      expect(c.state, DiagnosticState.stale);
      expect(c.current, isNull);
      source.record('sensor1').add(payload);
      expect(c.state, DiagnosticState.stale);
      source.record('sensor1').add(diagnosticPayload(now));
      expect(c.state, DiagnosticState.live);
    },
  );
  test(
    'offline clears live gauge and old cached record stays stale on reconnect',
    () {
      source.authorize();
      source.record('sensor1').add(diagnosticPayload(now));
      source.connected.add(false);
      expect(c.current, isNull);
      expect(c.state, DiagnosticState.offline);
      now = now.add(const Duration(seconds: 31));
      source.connected.add(true);
      expect(c.state, DiagnosticState.stale);
      expect(c.current, isNull);
    },
  );
  test(
    'server offset avoids interpreting device wall-clock skew as future data',
    () {
      source.authorize();
      source.offset.add(60000);
      source
          .record('sensor1')
          .add(diagnosticPayload(now.add(const Duration(minutes: 1))));
      expect(c.state, DiagnosticState.live);
    },
  );
  test('empty, wrong-medium, malformed and future snapshots clear current', () {
    source.authorize();
    source.record('sensor1').add(null);
    expect(c.state, DiagnosticState.empty);
    source.record('sensor1').add(diagnosticPayload(now, medium: 'BUFFER4'));
    expect(c.state, DiagnosticState.waiting);
    source.record('sensor1').add({'ph': 7});
    expect(c.state, DiagnosticState.invalid);
    source
        .record('sensor1')
        .add(diagnosticPayload(now.add(const Duration(seconds: 1))));
    expect(c.state, DiagnosticState.invalid);
    expect(c.current, isNull);
  });
  test(
    'device change cancels old subscription and clears chart and reading',
    () {
      source.authorize();
      source.record('sensor1').add(diagnosticPayload(now));
      c.selectDevice('sensor2');
      expect(source.record('sensor1').hasListener, false);
      expect(c.chart, isEmpty);
      expect(c.current, isNull);
      source.record('sensor1').add(diagnosticPayload(now));
      expect(c.current, isNull);
      source.record('sensor2').add(diagnosticPayload(now, uid: 'sensor2'));
      expect(c.current?.deviceId, 'sensor2');
    },
  );
  test('medium filter never treats buffers as fish and resets chart', () {
    source.authorize();
    source.record('sensor1').add(diagnosticPayload(now));
    c.selectMedium('BUFFER7');
    expect(c.chart, isEmpty);
    expect(c.current, isNull);
    source
        .record('sensor1')
        .add(diagnosticPayload(now, medium: 'BUFFER7', ph: 7.04));
    expect(c.current?.extrapolated, true);
    expect(c.current?.medium, 'BUFFER7');
  });
  test(
    'logout, role revocation and account switching cancel all data listeners',
    () {
      source.authorize();
      source.record('sensor1').add(diagnosticPayload(now));
      source.access.add(const DiagnosticAccess('inspector', false));
      expect(c.state, DiagnosticState.denied);
      expect(c.chart, isEmpty);
      expect(source.record('sensor1').hasListener, false);
      expect(source.devices.hasListener, false);
      source.authorize('admin');
      expect(c.current, isNull);
      source.access.add(const DiagnosticAccess(null, false));
      expect(c.state, DiagnosticState.denied);
    },
  );
  test(
    'permission denied stops listeners and hides previously cached data',
    () {
      source.authorize();
      source.record('sensor1').add(diagnosticPayload(now));
      source.record('sensor1').addError(const DiagnosticPermissionException());
      expect(c.state, DiagnosticState.permissionDenied);
      expect(c.current, isNull);
      expect(c.chart, isEmpty);
      expect(source.devices.hasListener, false);
    },
  );
  test('chart is bounded, ordered, immutable and ignores replayed updates', () {
    source.authorize();
    for (var i = 0; i < 130; i++) {
      source.record('sensor1').add(diagnosticPayload(now));
      now = now.add(const Duration(seconds: 1));
    }
    expect(c.chart.length, 120);
    expect(c.chart.first.timestamp, initial.add(const Duration(seconds: 10)));
    source.record('sensor1').add(diagnosticPayload(initial));
    expect(c.chart.length, 120);
    expect(c.current?.timestamp, now.subtract(const Duration(seconds: 1)));
    expect(() => c.chart.clear(), throwsUnsupportedError);
  });
  test(
    'deleted device and disposal clear data and cancel every subscription',
    () async {
      source.authorize();
      source.record('sensor1').add(diagnosticPayload(now));
      source.devices.add([]);
      expect(c.current, isNull);
      expect(c.chart, isEmpty);
      c.dispose();
      expect(source.access.hasListener, false);
      expect(source.connected.hasListener, false);
      expect(source.offset.hasListener, false);
      expect(source.devices.hasListener, false);
      // Replace with an unused controller for teardown.
      c = SensorDiagnosticsController(source, autoTick: false);
    },
  );
}
