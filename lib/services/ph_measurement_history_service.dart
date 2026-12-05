import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../models/telemetry.dart';
import 'firestore_sync_service.dart';
import 'firestore_sync_coordinator.dart';
import 'human_inspection_access.dart';

class PhMeasurementSaveResult {
  const PhMeasurementSaveResult({
    required this.id,
    required this.firestoreSync,
  });
  final String id;
  final FirestoreSyncResult firestoreSync;
}

class PhMeasurementHistoryService {
  PhMeasurementHistoryService({FirebaseDatabase? database})
    : _database = database ?? FirebaseDatabase.instance;

  final FirebaseDatabase _database;

  /// Confirmed, user-associated measurements live outside device telemetry.
  ///
  /// ESP32 firmware owns `/telemetry` and `/readings`; it must never be
  /// overwritten when an inspector records a measurement against a sample.
  DatabaseReference get _measurementHistory =>
      _database.ref('measurement_history');

  /// Saves one confirmed pH measurement.
  ///
  /// A fish/session ID must be supplied from a real
  /// collection session. Never generate a fake ID.
  Future<PhMeasurementSaveResult> saveMeasurement({
    required double phValue,
    required String status,
    required String fishOrSessionId,
    String source = 'ESP32',
    Telemetry? liveReading,
  }) async {
    if (!phValue.isFinite || phValue < 0 || phValue > 14) {
      throw ArgumentError('pH must be between 0 and 14.');
    }

    final sessionId = fishOrSessionId.trim();

    if (!RegExp(r'^[A-Za-z0-9 _.-]{1,100}$').hasMatch(sessionId)) {
      throw ArgumentError('Enter a valid fish/session ID (1–100 characters).');
    }
    if (source != 'Manual Entry' &&
        (liveReading == null ||
            !liveReading.hasValidSensorValues ||
            !liveReading.stableFish ||
            liveReading.isStale(DateTime.now().toUtc()) ||
            liveReading.ph != phValue)) {
      throw StateError(
        'Live recording requires a current, explicitly stable fish reading.',
      );
    }

    final cleanStatus = status.trim().toUpperCase();

    if (cleanStatus.isEmpty) {
      throw ArgumentError('Measurement status cannot be empty.');
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Sign in before saving a measurement.');
    await HumanInspectionAccess.require(uid);
    final key = liveReading == null
        ? null
        : 'ph-${sha256.convert(utf8.encode(jsonEncode([uid, sessionId, liveReading.deviceId, liveReading.timestamp.millisecondsSinceEpoch])))}';
    final recordRef = key == null
        ? _measurementHistory.push()
        : _measurementHistory.child(key);

    final recordId = recordRef.key;

    if (recordId == null) {
      throw StateError('Unable to create measurement record ID.');
    }

    final measurement = <String, Object>{
      'measurementId': recordId,
      'createdBy': uid,
      'fishOrSessionId': sessionId,
      'ph': phValue,
      'status': cleanStatus,
      'timestamp': ServerValue.timestamp,
      'source': source,
      if (liveReading != null) ...{
        'deviceId': liveReading.deviceId,
        'capturedAt': liveReading.timestamp.millisecondsSinceEpoch,
      },
    };

    // A confirmed record is immutable. Do not write the legacy FishSamples
    // current_reading path: it is intentionally denied by the current rules
    // and is not the ESP32's live telemetry source.
    try {
      await recordRef.set(measurement);
    } on Object {
      // A retried live submission has the same immutable ID. Confirm ownership
      // and provenance before treating a rejected create as already saved.
      if (key == null) rethrow;
      final existing = (await recordRef.get()).value;
      if (existing is! Map ||
          existing['createdBy'] != uid ||
          existing['fishOrSessionId'] != sessionId ||
          existing['ph'] != phValue ||
          existing['deviceId'] != liveReading!.deviceId ||
          existing['capturedAt'] !=
              liveReading.timestamp.millisecondsSinceEpoch) {
        rethrow;
      }
    }

    // RTDB is the confirmed primary record. Read back its server timestamp
    // before mirroring; if that read or Firestore fails, persist only a
    // deterministic UID-bound retry reference.
    var firestoreSync = FirestoreSyncResult.failed;
    try {
      final confirmed = await recordRef.get();
      if (confirmed.value is Map) {
        try {
          firestoreSync = await FirestoreSyncService.syncConfirmedMeasurement(
            uid: uid,
            id: recordId,
            record: Map<String, dynamic>.from(confirmed.value as Map),
          );
        } on Object {
          // The operation remains queued for retry.
        }
      } else {
        final queued = await FirestoreSyncService.queueReference(
          uid: uid,
          collection: 'measurement_history',
          id: recordId,
        );
        firestoreSync = queued
            ? FirestoreSyncResult.pending
            : FirestoreSyncResult.failed;
      }
    } on Object {
      final queued = await FirestoreSyncService.queueReference(
        uid: uid,
        collection: 'measurement_history',
        id: recordId,
      );
      firestoreSync = queued
          ? FirestoreSyncResult.pending
          : FirestoreSyncResult.failed;
    }

    return PhMeasurementSaveResult(id: recordId, firestoreSync: firestoreSync);
  }

  /// Reads saved measurement history.
  Future<List<Map<String, dynamic>>> getHistory() async {
    final snapshot = await _measurementHistory
        .orderByChild('createdBy')
        .equalTo(FirebaseAuth.instance.currentUser?.uid ?? '__signed_out__')
        .get();

    if (!snapshot.exists || snapshot.value == null) {
      return [];
    }

    final raw = snapshot.value;

    if (raw is! Map) {
      throw StateError('Unexpected measurement history format.');
    }

    final records = <Map<String, dynamic>>[];

    for (final entry in raw.entries) {
      if (entry.value is Map) {
        final record = Map<String, dynamic>.from(entry.value as Map);

        record.putIfAbsent('measurementId', () => entry.key.toString());

        records.add(record);
      }
    }

    records.sort((a, b) {
      final aTime = (a['timestamp'] as num?)?.toInt() ?? 0;
      final bTime = (b['timestamp'] as num?)?.toInt() ?? 0;

      return bTime.compareTo(aTime);
    });

    return records;
  }
}
