typedef MirrorCreate =
    Future<void> Function(
      String uid,
      String collection,
      String id,
      Map<String, Object?> data,
    );
typedef MirrorQueue =
    Future<void> Function(String uid, String collection, String id);
typedef MirrorRemove =
    Future<void> Function(String uid, String collection, String id);
typedef MirrorReadPrimary =
    Future<Map<String, Object?>?> Function(String collection, String id);

enum FirestoreSyncResult {
  completed,
  pending,
  pendingAdminReconciliation,
  failed,
}

/// A deleted RTDB record has no Firestore base document. Creating its
/// tombstone requires the trusted Admin SDK reconciliation script.
class MirrorReconciliationRequired implements Exception {
  const MirrorReconciliationRequired();
}

/// Testable coordination policy for non-atomic RTDB -> Firestore mirroring.
/// Concrete storage and the authenticated-session source are injected.
class FirestoreSyncCoordinator {
  const FirestoreSyncCoordinator({
    required this.currentUid,
    required this.createOrConfirm,
    required this.enqueue,
    required this.removePending,
  });

  final String? Function() currentUid;
  final MirrorCreate createOrConfirm;
  final MirrorQueue enqueue;
  final MirrorRemove removePending;

  Future<FirestoreSyncResult> mirror({
    required String uid,
    required String collection,
    required String id,
    required Map<String, Object?> data,
  }) async {
    try {
      if (currentUid() != uid) {
        await enqueue(uid, collection, id);
        return FirestoreSyncResult.pending;
      }
      await createOrConfirm(uid, collection, id, data);
      try {
        await removePending(uid, collection, id);
      } on Object {
        // The remote record is confirmed; a stale local retry is idempotent.
      }
      return FirestoreSyncResult.completed;
    } on MirrorReconciliationRequired {
      // The authoritative RTDB tombstone is durable; this local queue is only
      // an optimization for retries, not the sole record of pending work.
      try {
        await enqueue(uid, collection, id);
      } on Object {
        // The admin reconciler scans RTDB tombstones independently.
      }
      return FirestoreSyncResult.pendingAdminReconciliation;
    } on Object {
      try {
        await enqueue(uid, collection, id);
        return FirestoreSyncResult.pending;
      } on Object {
        return FirestoreSyncResult.failed;
      }
    }
  }

  Future<void> retry({
    required String uid,
    required Iterable<Map<String, String>> references,
    required MirrorReadPrimary readPrimary,
    required Future<Map<String, Object?>?> Function(
      String uid,
      String collection,
      String id,
      Map<String, Object?> source,
    )
    mapPrimary,
  }) async {
    if (currentUid() != uid) return;
    for (final ref in references.toList()) {
      if (currentUid() != uid || ref['uid'] != uid) continue;
      final collection = ref['collection'];
      final id = ref['id'];
      if (collection == null || id == null) continue;
      try {
        final primary = await readPrimary(collection, id);
        if (primary == null || currentUid() != uid) continue;
        final data = await mapPrimary(uid, collection, id, primary);
        if (data == null || currentUid() != uid) continue;
        await mirror(uid: uid, collection: collection, id: id, data: data);
      } on Object {
        // Keep failed entries for a later authenticated retry.
      }
    }
  }
}
