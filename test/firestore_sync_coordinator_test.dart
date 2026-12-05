import 'package:aqua_sense/services/firestore_sync_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeMirror {
  String? uid = 'alice';
  int failures = 0;
  int writes = 0;
  final documents = <String, Map<String, Object?>>{};
  final pending = <String, Map<String, String>>{};

  late final coordinator = FirestoreSyncCoordinator(
    currentUid: () => uid,
    createOrConfirm: (owner, collection, id, data) async {
      writes++;
      if (failures > 0) {
        failures--;
        throw StateError('offline');
      }
      final key = '$collection/$id';
      final prior = documents[key];
      if (prior != null &&
          (prior['inspectorUid'] != owner ||
              prior['inspectionId'] != id && prior['measurementId'] != id)) {
        throw StateError('conflict');
      }
      documents.putIfAbsent(key, () => Map.of(data));
    },
    enqueue: (owner, collection, id) async {
      pending['$owner|$collection|$id'] = {
        'uid': owner,
        'collection': collection,
        'id': id,
      };
    },
    removePending: (owner, collection, id) async {
      pending.remove('$owner|$collection|$id');
    },
  );
}

void main() {
  test('deterministic document ID makes repeated sync idempotent', () async {
    final fake = FakeMirror();
    final data = {
      'inspectionId': 'same-id',
      'inspectorUid': 'alice',
      'classification': 'Fresh',
    };
    expect(
      await fake.coordinator.mirror(
        uid: 'alice',
        collection: 'visual_inspections',
        id: 'same-id',
        data: data,
      ),
      FirestoreSyncResult.completed,
    );
    expect(
      await fake.coordinator.mirror(
        uid: 'alice',
        collection: 'visual_inspections',
        id: 'same-id',
        data: data,
      ),
      FirestoreSyncResult.completed,
    );
    expect(fake.documents, hasLength(1));
    expect(fake.writes, 2);
    expect(fake.pending, isEmpty);
  });

  test(
    'primary success with Firestore failure stays pending and retries safely',
    () async {
      final fake = FakeMirror()..failures = 1;
      final primaryRecord = {
        'createdBy': 'alice',
        'classification': 'Unable to classify',
      };
      final data = {
        'inspectionId': 'i1',
        'inspectorUid': 'alice',
        'classification': primaryRecord['classification']!,
      };
      expect(
        await fake.coordinator.mirror(
          uid: 'alice',
          collection: 'visual_inspections',
          id: 'i1',
          data: data,
        ),
        FirestoreSyncResult.pending,
      );
      expect(
        primaryRecord,
        containsPair('classification', 'Unable to classify'),
      );
      expect(fake.pending, contains('alice|visual_inspections|i1'));

      await fake.coordinator.retry(
        uid: 'alice',
        references: fake.pending.values,
        readPrimary: (collection, id) async => {
          'createdBy': 'alice',
          'classification': 'Unable to classify',
        },
        mapPrimary: (uid, collection, id, source) async => {
          'inspectionId': id,
          'inspectorUid': uid,
          'classification': source['classification']!,
        },
      );
      expect(
        fake.documents['visual_inspections/i1']?['classification'],
        'Unable to classify',
      );
      expect(fake.pending, isEmpty);
    },
  );

  test(
    'retry never processes another authenticated user pending reference',
    () async {
      final fake = FakeMirror()..uid = 'bob';
      await fake.coordinator.retry(
        uid: 'alice',
        references: const [
          {'uid': 'alice', 'collection': 'measurement_history', 'id': 'm1'},
        ],
        readPrimary: (collection, id) async =>
            fail('must not read another user record'),
        mapPrimary: (uid, collection, id, source) async => source,
      );
      expect(fake.writes, 0);
      expect(fake.documents, isEmpty);
    },
  );

  test(
    'a changed session queues under original UID instead of writing cross-account',
    () async {
      final fake = FakeMirror()..uid = 'bob';
      final completed = await fake.coordinator.mirror(
        uid: 'alice',
        collection: 'measurement_history',
        id: 'm2',
        data: {'measurementId': 'm2', 'inspectorUid': 'alice', 'ph': 6.4},
      );
      expect(completed, FirestoreSyncResult.pending);
      expect(fake.pending.keys.single, 'alice|measurement_history|m2');
      expect(fake.writes, 0);
    },
  );

  test(
    'reports failed if Firestore and durable retry storage both fail',
    () async {
      final fake = FakeMirror()..failures = 1;
      final coordinator = FirestoreSyncCoordinator(
        currentUid: () => 'alice',
        createOrConfirm: fake.coordinator.createOrConfirm,
        enqueue: (uid, collection, id) async =>
            throw StateError('local storage failed'),
        removePending: fake.coordinator.removePending,
      );
      final result = await coordinator.mirror(
        uid: 'alice',
        collection: 'visual_inspections',
        id: 'i-failed',
        data: {'inspectionId': 'i-failed', 'inspectorUid': 'alice'},
      );
      expect(result, FirestoreSyncResult.failed);
      expect(fake.documents, isEmpty);
    },
  );

  test(
    'missing Firestore base for a deleted RTDB record stays pending admin reconciliation',
    () async {
      final fake = FakeMirror();
      final result =
          await FirestoreSyncCoordinator(
            currentUid: () => fake.uid,
            createOrConfirm: (uid, collection, id, data) async =>
                throw const MirrorReconciliationRequired(),
            enqueue: fake.coordinator.enqueue,
            removePending: fake.coordinator.removePending,
          ).mirror(
            uid: 'alice',
            collection: 'visual_inspections',
            id: 'deleted-before-sync',
            data: {'inspectionId': 'deleted-before-sync', 'isDeleted': true},
          );
      expect(result, FirestoreSyncResult.pendingAdminReconciliation);
      expect(
        fake.pending.keys.single,
        'alice|visual_inspections|deleted-before-sync',
      );
    },
  );

  test(
    'RTDB tombstone remains durably reconcilable if local retry storage fails',
    () async {
      final coordinator = FirestoreSyncCoordinator(
        currentUid: () => 'alice',
        createOrConfirm: (uid, collection, id, data) async =>
            throw const MirrorReconciliationRequired(),
        enqueue: (uid, collection, id) async =>
            throw StateError('disk unavailable'),
        removePending: (uid, collection, id) async {},
      );
      expect(
        await coordinator.mirror(
          uid: 'alice',
          collection: 'visual_inspections',
          id: 'durable-tombstone',
          data: {'inspectionId': 'durable-tombstone', 'isDeleted': true},
        ),
        FirestoreSyncResult.pendingAdminReconciliation,
      );
    },
  );
}
