import 'dart:async';
import 'package:aqua_sense/services/sensor_monitor.dart';

class FakeSensorSource implements SensorSource {
  final auth = StreamController<SensorAccess>.broadcast(sync: true);
  final connected = StreamController<bool>.broadcast(sync: true);
  final offset = StreamController<int>.broadcast(sync: true);
  final fish = StreamController<Object?>.broadcast(sync: true);
  final diagnostics = StreamController<Object?>.broadcast(sync: true);
  Object? fishValue, diagnosticValue, probeError;
  DateTime now = DateTime.now().toUtc();
  int probes = 0;
  Completer<SensorSnapshot>? pendingProbe;

  @override
  Stream<SensorAccess> watchAccess() => auth.stream;
  @override
  Stream<bool> watchConnected() => connected.stream;
  @override
  Stream<int> watchOffset() => offset.stream;
  @override
  Stream<Object?> watchFish() => fish.stream;
  @override
  Stream<Object?> watchDiagnostics() => diagnostics.stream;
  @override
  Future<SensorSnapshot> probe({required bool diagnostics}) async {
    probes++;
    if (probeError != null) throw probeError!;
    if (pendingProbe != null) return pendingProbe!.future;
    return SensorSnapshot(fishValue, diagnosticValue, now);
  }

  void authorize({bool diagnosticAccess = true}) {
    auth.add(SensorAccess('inspector', true, diagnosticAccess));
    offset.add(0);
    connected.add(true);
    publish();
  }

  void publish() {
    fish.add(fishValue);
    diagnostics.add(diagnosticValue);
  }

  Future<void> close() async {
    await Future.wait([
      auth.close(),
      connected.close(),
      offset.close(),
      fish.close(),
      diagnostics.close(),
    ]);
  }
}

Map<String, Object> fishSnapshot(
  DateTime now, {
  String id = 'sensor1',
  bool stable = true,
}) => {
  'deviceId': id,
  'ph': 6.5,
  'adcRaw': 2048,
  'measuredVoltage': 1.65,
  'timestamp': now.millisecondsSinceEpoch,
  'mode': 'FISH',
  'stable': stable,
};
Map<String, Object> diagnosticSnapshot(DateTime now, {String id = 'sensor1'}) =>
    {
      'deviceId': id,
      'ph': 7.05,
      'adcRaw': 2048,
      'measuredVoltage': 1.65,
      'timestamp': now.millisecondsSinceEpoch,
      'mode': 'SENSOR_TEST',
      'stable': true,
      'medium': 'WATER',
      'extrapolated': true,
    };
