import 'dart:typed_data';
import 'dart:async';

import 'package:aqua_sense/core/config/supabase_config.dart';
import 'package:aqua_sense/models/experimental_ai.dart';
import 'package:aqua_sense/models/visual_inspection.dart';
import 'package:aqua_sense/models/visual_inspection_history.dart';
import 'package:aqua_sense/services/cloud_history_service.dart';
import 'package:aqua_sense/services/human_inspection_access.dart';
import 'package:aqua_sense/services/local_history_store.dart';
import 'package:aqua_sense/services/pending_inspection_store.dart';
import 'package:aqua_sense/services/supabase_storage_service.dart';
import 'package:aqua_sense/services/workspace_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

InspectionDraft draft({String id = 'stable-id', Uint8List? bytes}) =>
    InspectionDraft(
      fishId: 'FISH01',
      part: FishPart.gills,
      result: VisualFreshness.inconclusive,
      model: ExperimentalFishModel.gills,
      width: 4,
      height: 4,
      inferenceStatus: 'modelUnavailable',
      inspectionId: id,
      imageBytes:
          bytes ??
          Uint8List.fromList(img.encodePng(img.Image(width: 4, height: 4))),
    );

WorkspaceData workspace(
  String uid,
  Future<String> Function(InspectionDraft) saver, {
  bool Function()? active,
}) => WorkspaceData(
  ownerUid: uid,
  live: const Stream.empty(),
  readings: const Stream.empty(),
  canWriteCloud: true,
  cloudInspectionSaver: saver,
  isCurrentOwner: active,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'legacy verified staff remain human while Supabase bootstrap is repaired',
    () {
      for (final claims in [
        {'role': 'admin', 'email_verified': true},
        {'app_role': 'inspector', 'email_verified': true},
      ]) {
        expect(HumanInspectionAccess.isVerifiedHuman(true, claims), isTrue);
        expect(HumanInspectionAccess.permits(true, claims), isFalse);
      }
      expect(
        HumanInspectionAccess.isVerifiedHuman(true, {
          'role': 'ph_device',
          'app_role': 'admin',
          'email_verified': true,
        }),
        isFalse,
      );
    },
  );

  test(
    'all verified human roles pass; unverified, missing and mixed device claims fail',
    () {
      for (final role in HumanInspectionAccess.roles) {
        final claims = {
          'role': 'authenticated',
          'app_role': role,
          'email_verified': true,
        };
        expect(HumanInspectionAccess.permits(true, claims), isTrue);
        expect(HumanInspectionAccess.permits(false, claims), isFalse);
        expect(
          HumanInspectionAccess.permits(true, {...claims, 'role': 'ph_device'}),
          isFalse,
        );
      }
      expect(
        HumanInspectionAccess.permits(true, {'email_verified': true}),
        isFalse,
      );
    },
  );

  test(
    'configuration rejects missing, wrong project, malformed and privileged keys',
    () {
      const url = 'https://lctbjufgqmuvkzshhsdl.supabase.co';
      expect(SupabaseConfig.validate(url, 'sb_publishable_fixture'), isTrue);
      for (final key in ['', 'garbage', 'sb_secret_fixture', 'eyJ.bad.jwt']) {
        expect(SupabaseConfig.validate(url, key), isFalse);
      }
      expect(
        SupabaseConfig.validate(
          'https://another.supabase.co',
          'sb_publishable_fixture',
        ),
        isFalse,
      );
      expect(
        SupabaseConfig.validate('$url/path', 'sb_publishable_fixture'),
        isFalse,
      );
    },
  );

  test(
    'image preparation rejects invalid/oversized inputs and emits deterministic JPEG',
    () {
      for (final bytes in [
        Uint8List(0),
        Uint8List.fromList([1, 2, 3]),
        Uint8List(10485761),
      ]) {
        expect(
          () => SupabaseStorageService.prepareImage(bytes),
          throwsFormatException,
        );
      }
      final bytes = draft().imageBytes!;
      final first = SupabaseStorageService.prepareImage(bytes);
      expect(first.take(2), [255, 216]);
      expect(img.decodeJpg(first), isNotNull);
      expect(first, SupabaseStorageService.prepareImage(bytes));
    },
  );

  test(
    'interrupted save survives a new workspace with same ID, image and Inconclusive result',
    () async {
      final first = workspace(
        'alice',
        (_) async => throw StateError('network disconnected'),
      );
      final outcome = await first.saveInspection(draft());
      expect(outcome.cloud, isFalse);
      expect(first.pendingInspectionCount, 1);
      expect(first.inspections.single.syncStatus, contains('pending'));
      first.dispose();
      final seen = <InspectionDraft>[];
      final second = workspace('alice', (item) async {
        seen.add(item);
        return item.inspectionId!;
      });
      addTearDown(second.dispose);
      await second.retryPendingInspections();
      expect(seen.single.inspectionId, 'stable-id');
      expect(seen.single.imageBytes, draft().imageBytes);
      expect(seen.single.result, VisualFreshness.inconclusive);
      expect(second.pendingInspectionCount, 0);
      expect(await PendingInspectionStore().load('alice'), isEmpty);
    },
  );

  test(
    'permission failures retain evidence; another UID cannot load or retry it',
    () async {
      var calls = 0;
      final first = workspace('alice', (_) async {
        calls++;
        throw StateError('permission-denied');
      });
      addTearDown(first.dispose);
      await first.saveInspection(draft());
      await first.retryPendingInspections();
      expect(calls, 2);
      expect(first.pendingInspectionCount, 1);
      final other = workspace('bob', (_) async {
        fail('Cross-user retry');
      });
      addTearDown(other.dispose);
      await other.retryPendingInspections();
      expect(other.inspections, isEmpty);
      expect(await PendingInspectionStore().load('alice'), hasLength(1));
    },
  );

  test(
    'ambiguous remote success retries the same ID; double-click has one pending record',
    () async {
      var online = false;
      final remoteIds = <String>{};
      final data = workspace('alice', (item) async {
        remoteIds.add(item.inspectionId!);
        if (!online) throw StateError('response lost after server accepted');
        return item.inspectionId!;
      });
      addTearDown(data.dispose);
      await data.saveInspection(draft());
      await data.saveInspection(draft());
      expect(data.pendingInspectionCount, 1);
      online = true;
      await data.retryPendingInspections();
      expect(remoteIds, {'stable-id'});
      expect(data.pendingInspectionCount, 0);
    },
  );

  test('changed evidence cannot overwrite an existing pending ID', () async {
    final data = workspace('alice', (_) async => throw StateError('offline'));
    addTearDown(data.dispose);
    await data.saveInspection(draft());
    final different = Uint8List.fromList(
      img.encodePng(img.Image(width: 5, height: 4)),
    );
    await expectLater(
      data.saveInspection(draft(bytes: different)),
      throwsStateError,
    );
    expect(
      (await PendingInspectionStore().load('alice')).single.draft.imageBytes,
      draft().imageBytes,
    );
  });

  test(
    'account switch stops retries; legacy global History is retained but never adopted',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('aqua_sense.local_inspections.v1', '[]');
      expect(
        await LocalHistoryStore(ownerUid: 'alice').loadInspections(),
        isEmpty,
      );
      expect(prefs.containsKey('aqua_sense.local_inspections.v1'), isTrue);
      var active = true;
      final data = workspace(
        'alice',
        (_) async => throw StateError('offline'),
        active: () => active,
      );
      addTearDown(data.dispose);
      await data.saveInspection(draft());
      active = false;
      await data.retryPendingInspections();
      expect(data.pendingInspectionCount, 1);
    },
  );

  test(
    'an optimistic RTDB event cannot mark an unconfirmed save as cloud history',
    () async {
      final stream = StreamController<List<VisualInspectionHistoryRecord>>();
      final data = WorkspaceData(
        ownerUid: 'alice',
        live: const Stream.empty(),
        readings: const Stream.empty(),
        visual: stream.stream,
        canWriteCloud: true,
        cloudInspectionSaver: (item) async {
          stream.add([
            VisualInspectionHistoryRecord(
              id: item.inspectionId!,
              part: item.part,
              timestamp: DateTime.now().toUtc(),
              classification: 'Inconclusive',
              imageUsable: true,
              width: 4,
              height: 4,
              experimentalModel: item.model.filename,
              inferenceStatus: 'modelUnavailable',
              ownerUid: 'alice',
            ),
          ]);
          await Future<void>.delayed(Duration.zero);
          throw StateError('Server confirmation unavailable');
        },
      );
      addTearDown(data.dispose);
      addTearDown(stream.close);
      final outcome = await data.saveInspection(draft());
      expect(outcome.cloud, isFalse);
      expect(data.inspections, hasLength(1));
      expect(data.inspections.single.local, isTrue);
      expect(data.inspections.single.syncStatus, contains('pending'));
      expect(data.pendingInspectionCount, 1);
    },
  );
}
