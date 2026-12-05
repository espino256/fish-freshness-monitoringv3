/// A confirmed pH measurement associated with a fish/session ID.
///
/// Stored in `/measurement_history` (inspector accounts) or, when the cloud
/// refuses the write, on this device only.
class PhMeasurementRecord {
  const PhMeasurementRecord({
    required this.id,
    required this.fishOrSessionId,
    required this.ph,
    required this.status,
    required this.source,
    required this.timestamp,
    this.local = false,
    this.deviceId,
    this.capturedAt,
  });

  final String id;
  final String fishOrSessionId;
  final double ph;

  /// Upper-case band label such as `FRESH`, `MODERATE`, `SPOILED`.
  final String status;
  final String source;
  final DateTime timestamp;
  final String? deviceId;
  final DateTime? capturedAt;

  /// True when the record exists only on this device.
  final bool local;

  factory PhMeasurementRecord.fromFirebase(String id, Object? value) {
    if (value is! Map) {
      throw const FormatException('Measurement record must be an object.');
    }
    final data = Map<String, dynamic>.from(value);
    final ph = data['ph'];
    final timestamp = data['timestamp'];
    final session = data['fishOrSessionId'];
    final status = data['status'];
    final source = data['source'];
    if (ph is! num ||
        !ph.isFinite ||
        ph < 0 ||
        ph > 14 ||
        timestamp is! num ||
        !timestamp.isFinite ||
        timestamp <= 0 ||
        session is! String ||
        status is! String ||
        source is! String) {
      throw const FormatException('Measurement record has invalid fields.');
    }
    return PhMeasurementRecord(
      id: id,
      fishOrSessionId: session,
      ph: ph.toDouble(),
      status: status,
      source: source,
      deviceId: data['deviceId'] as String?,
      capturedAt: data['capturedAt'] is num
          ? DateTime.fromMillisecondsSinceEpoch(
              (data['capturedAt'] as num).toInt(),
              isUtc: true,
            )
          : null,
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        timestamp.toInt(),
        isUtc: true,
      ),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'fishOrSessionId': fishOrSessionId,
    'ph': ph,
    'status': status,
    'source': source,
    'timestamp': timestamp.toUtc().millisecondsSinceEpoch,
    if (deviceId != null) 'deviceId': deviceId,
    if (capturedAt != null) 'capturedAt': capturedAt!.millisecondsSinceEpoch,
  };

  factory PhMeasurementRecord.fromLocalJson(Map<String, dynamic> json) {
    final ph = json['ph'];
    final timestamp = json['timestamp'];
    if (ph is! num || timestamp is! num || json['id'] is! String) {
      throw const FormatException('Local measurement is invalid.');
    }
    return PhMeasurementRecord(
      id: json['id'] as String,
      fishOrSessionId: (json['fishOrSessionId'] as String?) ?? '-',
      ph: ph.toDouble(),
      status: (json['status'] as String?) ?? 'UNKNOWN',
      source: (json['source'] as String?) ?? 'Manual Entry',
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        timestamp.toInt(),
        isUtc: true,
      ),
      local: true,
      deviceId: json['deviceId'] as String?,
      capturedAt: json['capturedAt'] is num
          ? DateTime.fromMillisecondsSinceEpoch(
              (json['capturedAt'] as num).toInt(),
              isUtc: true,
            )
          : null,
    );
  }
}
