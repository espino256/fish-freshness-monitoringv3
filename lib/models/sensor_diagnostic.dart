/// Isolated diagnostic contract. Voltage is volts on the wire, mV in the UI.
/// Deliberately has no freshness classifier or history serialization method.
class SensorDiagnostic {
  const SensorDiagnostic({
    required this.deviceId,
    required this.ph,
    required this.adcRaw,
    required this.voltage,
    required this.timestamp,
    required this.medium,
    required this.extrapolated,
  });

  final String deviceId, medium;
  final double ph, adcRaw, voltage;
  final DateTime timestamp;
  final bool extrapolated;
  bool get stable => true; // V3.1 publishes only stable snapshots.
  double get millivolts => voltage * 1000;
  static const media = ['WATER', 'BUFFER4', 'BUFFER7'];
  static const fields = {
    'deviceId',
    'ph',
    'adcRaw',
    'measuredVoltage',
    'timestamp',
    'medium',
    'stable',
    'extrapolated',
    'mode',
  };

  factory SensorDiagnostic.parse(String uid, Object? value, DateTime now) {
    if (value is! Map ||
        value.length != fields.length ||
        value.keys.any((key) => !fields.contains(key))) {
      throw const FormatException('Invalid diagnostic fields.');
    }
    double number(String key, double min, double max) {
      final n = value[key];
      if (n is! num || !n.isFinite || n < min || n > max) {
        throw FormatException('Invalid diagnostic $key.');
      }
      return n.toDouble();
    }

    final ph = number('ph', 0, 14);
    final adc = number('adcRaw', 0, 4095);
    final millis = number('timestamp', 1, 8640000000000000);
    if (uid.isEmpty ||
        value['deviceId'] != uid ||
        adc <= 0 ||
        adc >= 4095 ||
        millis != millis.truncateToDouble() ||
        millis > now.millisecondsSinceEpoch ||
        !media.contains(value['medium']) ||
        value['stable'] != true ||
        value['mode'] != 'SENSOR_TEST' ||
        value['extrapolated'] is! bool ||
        value['extrapolated'] != (ph < 4 || ph > 7)) {
      throw const FormatException('Ineligible diagnostic snapshot.');
    }
    return SensorDiagnostic(
      deviceId: uid,
      ph: ph,
      adcRaw: adc,
      voltage: number('measuredVoltage', 0, 3.3),
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        millis.toInt(),
        isUtc: true,
      ),
      medium: value['medium'] as String,
      extrapolated: value['extrapolated'] as bool,
    );
  }

  bool isStale(DateTime now) =>
      now.difference(timestamp) >= const Duration(seconds: 30);
}
