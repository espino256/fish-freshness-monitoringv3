import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_database/firebase_database.dart' as rtdb;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firestore_sync_coordinator.dart';

/// Client-side, deterministic mirror of records whose primary RTDB write has
/// already been confirmed. Realtime Database remains authoritative.
abstract final class FirestoreSyncService {
  static const _queueKey = 'firestore_pending_sync_v1';

  static Future<int> pendingCount(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    return _readQueue(prefs).values.where((row) => row['uid'] == uid).length;
  }

  // Serialize read/modify/write operations so simultaneous profile, measurement
  // and inspection mirrors cannot drop each other's retry references.
  static Future<void> _queueMutation = Future<void>.value();
  static Future<void> _mutateQueue(
    void Function(Map<String, Map<String, String>>) change,
  ) {
    final operation = _queueMutation.catchError((_) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final pending = _readQueue(prefs);
      change(pending);
      if (!await prefs.setString(_queueKey, jsonEncode(pending))) {
        throw StateError('Firestore retry reference could not be persisted.');
      }
    });
    _queueMutation = operation;
    return operation;
  }

  static FirestoreSyncCoordinator get _coordinator => FirestoreSyncCoordinator(
    currentUid: () => FirebaseAuth.instance.currentUser?.uid,
    createOrConfirm: _createOrConfirm,
    enqueue: _enqueue,
    removePending: _removePending,
  );

  static Future<bool> queueReference({
    required String uid,
    required String collection,
    required String id,
  }) async {
    try {
      await _enqueue(uid, collection, id);
      return true;
    } on Object catch (error) {
      debugPrint(
        'Firestore retry reference could not be persisted (${error.runtimeType}).',
      );
      return false;
    }
  }

  static Future<void> ensureCurrentUserProfile({String? expectedUid}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || (expectedUid != null && expectedUid != user.uid)) {
      return;
    }
    final profile = await FirebaseDatabase.instance
        .ref('users/${user.uid}')
        .get();
    final value = profile.value;
    final row = value is Map
        ? Map<String, dynamic>.from(value)
        : <String, dynamic>{};
    final email = user.email ?? row['email'];
    final name = user.displayName ?? row['displayName'];
    final createdAt = row['createdAt'];
    if (email is! String || email.isEmpty || createdAt is! num) return;
    await _syncOrQueue(
      uid: user.uid,
      collection: 'users',
      id: user.uid,
      data: {
        'uid': user.uid,
        'email': email,
        if (name is String && name.isNotEmpty) 'displayName': name,
        'createdAt': Timestamp.fromMillisecondsSinceEpoch(createdAt.toInt()),
        'updatedAt': FieldValue.serverTimestamp(),
      },
    );
  }

  static Future<FirestoreSyncResult> syncConfirmedInspection({
    required String uid,
    required String id,
    required Map<String, dynamic> record,
  }) async {
    final ownerUid = record['createdBy'];
    if (ownerUid is! String || ownerUid.isEmpty) {
      throw StateError('Inspection has no trusted RTDB owner.');
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('Authenticated account changed before Firestore sync.');
    }
    if (ownerUid != uid) {
      final token = await user.getIdTokenResult();
      final claims = token.claims ?? const <String, Object?>{};
      final role = claims['app_role'] ?? claims['role'];
      if (!user.emailVerified || role != 'admin') {
        throw StateError(
          'Only the owner or a verified admin can sync this inspection.',
        );
      }
    }
    final storage = record['imageStorage'];
    final safeStorage = storage is Map
        ? Map<String, dynamic>.from(storage)
        : null;
    final data = <String, dynamic>{
      'inspectionId': id,
      'inspectorUid': ownerUid,
      'part': record['part'],
      'classification': record['classification'],
      'classificationStatus':
          const {
            'Fresh',
            'Moderate',
            'Spoiled',
          }.contains(record['classification'])
          ? 'classified'
          : 'unclassified',
      'imageUsable': record['imageUsable'],
      'width': record['width'],
      'height': record['height'],
      'modelIdentity': record['experimentalModel'],
      'inferenceStatus': record['inferenceStatus'],
      if (record['modelMappingVerified'] is bool)
        'modelMappingVerified': record['modelMappingVerified'],
      'imageSource': record['imageSource'],
      'recordSchemaVersion': 1,
      'revision': record['revision'] is num
          ? (record['revision'] as num).toInt()
          : 1,
      if (record['timestamp'] is num)
        'inspectedAt': Timestamp.fromMillisecondsSinceEpoch(
          (record['timestamp'] as num).toInt(),
        ),
      if (safeStorage != null)
        'imageStorage': {
          'provider': safeStorage['provider'],
          'bucket': safeStorage['bucket'],
          'objectPath': safeStorage['objectPath'],
          'contentType': safeStorage['contentType'],
          'sizeBytes': safeStorage['sizeBytes'],
          'sha256': safeStorage['sha256'],
        },
    };
    for (final key in [
      'ph',
      'confidence',
      'meanHue',
      'meanSaturation',
      'meanValue',
      'redFraction',
      'usableFraction',
    ]) {
      final value = record[key];
      if (value is num && value.isFinite) data[key] = value;
    }
    for (final key in [
      'notes',
      'sessionId',
      'measurementId',
      'updatedBy',
      'deletedBy',
      'deletionReason',
    ]) {
      if (record[key] is String) data[key] = record[key];
    }
    if (record['updatedAt'] is num) {
      data['updatedAt'] = Timestamp.fromMillisecondsSinceEpoch(
        (record['updatedAt'] as num).toInt(),
      );
    }
    if (record['deletedAt'] is num) {
      data['deletedAt'] = Timestamp.fromMillisecondsSinceEpoch(
        (record['deletedAt'] as num).toInt(),
      );
    }
    if (record['isDeleted'] == true) data['isDeleted'] = true;
    final result = await _syncOrQueue(
      uid: uid,
      collection: 'visual_inspections',
      id: id,
      data: data,
    );
    if (record['isDeleted'] == true &&
        result == FirestoreSyncResult.completed) {
      final marked = await _markTombstoneSynchronized(
        actorUid: uid,
        id: id,
        ownerUid: ownerUid,
        revision: (data['revision'] as num).toInt(),
      );
      if (!marked) {
        await queueReference(
          uid: uid,
          collection: 'visual_inspections',
          id: id,
        );
        return FirestoreSyncResult.pendingAdminReconciliation;
      }
    }
    return result;
  }

  static Future<bool> _markTombstoneSynchronized({
    required String actorUid,
    required String id,
    required String ownerUid,
    required int revision,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != actorUid) return false;
    final reference = FirebaseDatabase.instance.ref('visual_inspections/$id');
    final sourceSnapshot = await reference.get();
    if (sourceSnapshot.value is! Map) return false;
    final source = Map<String, dynamic>.from(sourceSnapshot.value as Map);
    if (source['createdBy'] != ownerUid ||
        source['isDeleted'] != true ||
        source['revision'] != revision) {
      return false;
    }
    if (source['firestoreSync'] is Map &&
        source['firestoreSync']['status'] == 'synced') {
      return true;
    }
    final transaction = await reference.child('firestoreSync').runTransaction((
      current,
    ) {
      if (current is! Map ||
          current['status'] != 'pending_admin_reconciliation') {
        return rtdb.Transaction.abort();
      }
      return rtdb.Transaction.success({
        'status': 'synced',
        'syncedAt': ServerValue.timestamp,
        'syncedBy': actorUid,
      });
    }, applyLocally: false);
    if (transaction.committed) return true;
    final latest = await reference.child('firestoreSync').get();
    return latest.child('status').value == 'synced';
  }

  static Future<FirestoreSyncResult> syncConfirmedMeasurement({
    required String uid,
    required String id,
    required Map<String, dynamic> record,
  }) async {
    final timestamp = record['capturedAt'] ?? record['timestamp'];
    final data = <String, dynamic>{
      'measurementId': id,
      'inspectorUid': uid,
      'fishOrSessionId': record['fishOrSessionId'],
      'ph': record['ph'],
      'status': record['status'],
      'source': record['source'],
      'recordSchemaVersion': 1,
      if (timestamp is num)
        'measuredAt': Timestamp.fromMillisecondsSinceEpoch(timestamp.toInt()),
    };
    return _syncOrQueue(
      uid: uid,
      collection: 'measurement_history',
      id: id,
      data: data,
    );
  }

  static Future<FirestoreSyncResult> _syncOrQueue({
    required String uid,
    required String collection,
    required String id,
    required Map<String, dynamic> data,
  }) async {
    final completed = await _coordinator.mirror(
      uid: uid,
      collection: collection,
      id: id,
      data: data,
    );
    debugPrint('Firestore mirror ${completed.name} for $collection/$id.');
    return completed;
  }

  static Future<void> _createOrConfirm(
    String uid,
    String collection,
    String id,
    Map<String, dynamic> data,
  ) async {
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Authenticated account changed before Firestore sync.');
    }
    final reference = FirebaseFirestore.instance.collection(collection).doc(id);
    final existing = await reference
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 12));
    if (existing.exists) {
      if (collection == 'visual_inspections' &&
          (data['revision'] as num? ?? 1) > 1) {
        await _applyInspectionRevision(uid, id, data);
        return;
      }
      final row = existing.data();
      Object? owner;
      String identityKey;
      if (collection == 'users') {
        owner = row == null ? null : row['uid'];
        identityKey = 'uid';
      } else if (collection == 'visual_inspections') {
        owner = row == null ? null : row['inspectorUid'];
        identityKey = 'inspectionId';
      } else {
        owner = row == null ? null : row['inspectorUid'];
        identityKey = 'measurementId';
      }
      final comparable = Map<String, dynamic>.from(data)..remove('updatedAt');
      final expectedOwner = collection == 'users' ? uid : data['inspectorUid'];
      if (owner == expectedOwner &&
          row != null &&
          row[identityKey] == id &&
          comparable.entries.every(
            (entry) => _sameValue(row[entry.key], entry.value),
          )) {
        return;
      }
      throw StateError('Firestore document ID conflicts with another record.');
    }
    if (collection == 'visual_inspections' && data['isDeleted'] == true) {
      throw const MirrorReconciliationRequired();
    }
    await reference.set(data).timeout(const Duration(seconds: 12));
  }

  static bool _sameValue(Object? existing, Object? expected) {
    if (existing is Timestamp && expected is Timestamp) {
      return existing.seconds == expected.seconds &&
          existing.nanoseconds == expected.nanoseconds;
    }
    if (existing is Map && expected is Map) {
      if (existing.length != expected.length) return false;
      return expected.entries.every(
        (entry) => _sameValue(existing[entry.key], entry.value),
      );
    }
    return existing == expected;
  }

  static Future<void> _applyInspectionRevision(
    String uid,
    String id,
    Map<String, dynamic> incoming,
  ) async {
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Authenticated account changed before revision sync.');
    }
    final reference = FirebaseFirestore.instance
        .collection('visual_inspections')
        .doc(id);
    await FirebaseFirestore.instance.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      if (!snapshot.exists) {
        if (incoming['isDeleted'] == true) {
          throw const MirrorReconciliationRequired();
        }
        throw StateError(
          'Firestore base record is missing; run approved backfill first.',
        );
      }
      final existing = snapshot.data()!;
      final currentRevision = (existing['revision'] as num?)?.toInt() ?? 1;
      final nextRevision = (incoming['revision'] as num).toInt();
      final ownerUid = incoming['inspectorUid'];
      if (existing['inspectorUid'] != ownerUid ||
          existing['inspectionId'] != id) {
        throw StateError('Firestore revision owner or identity mismatch.');
      }
      if (nextRevision < currentRevision) {
        throw StateError(
          'A stale revision cannot replace a newer Firestore revision.',
        );
      }
      if (nextRevision == currentRevision) {
        final deletionMatches =
            (existing['isDeleted'] == true) ==
                (incoming['isDeleted'] == true) &&
            _sameValue(existing['deletedBy'], incoming['deletedBy']) &&
            _sameValue(existing['deletedAt'], incoming['deletedAt']) &&
            _sameValue(existing['deletionReason'], incoming['deletionReason']);
        final metadataMatches = [
          'sessionId',
          'notes',
          'measurementId',
        ].every((field) => _sameValue(existing[field], incoming[field]));
        if (deletionMatches && metadataMatches) return;
        throw StateError(
          'Equal revisions contain conflicting inspection state.',
        );
      }
      if (existing['isDeleted'] == true) {
        throw StateError(
          'A deleted Firestore inspection cannot be resurrected.',
        );
      }
      for (final field in [
        'part',
        'classification',
        'classificationStatus',
        'imageUsable',
        'width',
        'height',
        'modelIdentity',
        'inferenceStatus',
        'imageSource',
        'inspectedAt',
        'imageStorage',
        'ph',
        'confidence',
        'modelMappingVerified',
      ]) {
        if (!_sameValue(existing[field], incoming[field])) {
          throw StateError(
            'Protected inspection evidence changed during metadata revision.',
          );
        }
      }
      transaction.update(reference, {
        'revision': nextRevision,
        'updatedBy': incoming['updatedBy'] ?? uid,
        if (incoming['updatedAt'] != null) 'updatedAt': incoming['updatedAt'],
        if (incoming['isDeleted'] == true) 'isDeleted': true,
        if (incoming['deletedAt'] != null) 'deletedAt': incoming['deletedAt'],
        if (incoming['deletedBy'] != null) 'deletedBy': incoming['deletedBy'],
        if (incoming['deletionReason'] != null)
          'deletionReason': incoming['deletionReason'],
        'sessionId': incoming.containsKey('sessionId')
            ? incoming['sessionId']
            : FieldValue.delete(),
        'notes': incoming.containsKey('notes')
            ? incoming['notes']
            : FieldValue.delete(),
        'measurementId': incoming.containsKey('measurementId')
            ? incoming['measurementId']
            : FieldValue.delete(),
      });
    });
  }

  static Future<void> _enqueue(String uid, String collection, String id) async {
    final key = '$uid|$collection|$id';
    await _mutateQueue(
      (pending) =>
          pending[key] = {'uid': uid, 'collection': collection, 'id': id},
    );
  }

  static Future<void> _removePending(
    String uid,
    String collection,
    String id,
  ) async {
    await _mutateQueue((pending) => pending.remove('$uid|$collection|$id'));
  }

  static Map<String, Map<String, String>> _readQueue(
    SharedPreferences preferences,
  ) {
    final raw = preferences.getString(_queueKey);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded.values.any((row) => row is! Map)) {
        throw const FormatException('Invalid mirror retry queue.');
      }
      return {
        for (final entry in decoded.entries)
          if (entry.value is Map)
            entry.key.toString(): Map<String, String>.from(
              (entry.value as Map).map(
                (key, value) => MapEntry(key.toString(), value.toString()),
              ),
            ),
      };
    } on Object {
      throw StateError(
        'Firestore retry queue is unreadable. Local data has been retained.',
      );
    }
  }

  /// Retries actor-scoped references from authoritative RTDB data. Admins may
  /// synchronize another owner's row only when current custom claims allow it.
  static Future<void> retryPending({required String uid}) async {
    if (FirebaseAuth.instance.currentUser?.uid != uid) return;
    final preferences = await SharedPreferences.getInstance();
    final pending = _readQueue(preferences);
    for (final operation in pending.values.toList()) {
      if (operation['uid'] != uid ||
          FirebaseAuth.instance.currentUser?.uid != uid) {
        continue;
      }
      final collection = operation['collection'];
      final id = operation['id'];
      if (id == null) continue;
      try {
        if (collection == 'users') {
          await ensureCurrentUserProfile(expectedUid: uid);
        } else if (collection == 'visual_inspections') {
          final snapshot = await FirebaseDatabase.instance
              .ref('visual_inspections/$id')
              .get();
          final value = snapshot.value;
          if (value is! Map) continue;
          final ownerUid = value['createdBy'];
          final user = FirebaseAuth.instance.currentUser;
          final token = await user?.getIdTokenResult();
          final role = token?.claims?['app_role'] ?? token?.claims?['role'];
          if (ownerUid != uid &&
              (user?.emailVerified != true || role != 'admin')) {
            continue;
          }
          await syncConfirmedInspection(
            uid: uid,
            id: id,
            record: Map<String, dynamic>.from(value),
          );
        } else if (collection == 'measurement_history') {
          final snapshot = await FirebaseDatabase.instance
              .ref('measurement_history/$id')
              .get();
          final value = snapshot.value;
          if (value is! Map || value['createdBy'] != uid) continue;
          await syncConfirmedMeasurement(
            uid: uid,
            id: id,
            record: Map<String, dynamic>.from(value),
          );
        }
      } on Object {
        // Keep the operation queued for a later online/authenticated retry.
      }
    }
  }
}
