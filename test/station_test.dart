import 'dart:async';

import 'package:aqua_sense/models/inspection_entry.dart';
import 'package:aqua_sense/models/station.dart';
import 'package:aqua_sense/models/visual_inspection.dart';
import 'package:aqua_sense/screens/unclaimed_captures_screen.dart';
import 'package:aqua_sense/widgets/station_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime.utc(2026, 12, 2, 8);

StationSession session({
  StationHolder holder = const StationHolder(
    kind: StationHolderKind.account,
    uid: 'ana',
    name: 'Ana',
    section: 'BSFi 2A',
  ),
  String startedBy = 'ana',
  DateTime? lastActiveAt,
}) => StationSession(
  stationId: defaultStationId,
  sessionId: 's1',
  holder: holder,
  startedBy: startedBy,
  startedAt: t0,
  lastActiveAt: lastActiveAt ?? t0,
);

InspectionEntry capture(String id, DateTime at, {bool local = false}) =>
    InspectionEntry(
      id: id,
      fishId: 'fish-1',
      part: null,
      result: VisualFreshness.inconclusive,
      timestamp: at,
      local: local,
    );

void main() {
  group('StationSession', () {
    test('expires after the idle timeout', () {
      final s = session();
      expect(s.isExpired(t0.add(const Duration(minutes: 19))), isFalse);
      expect(s.isExpired(t0.add(stationIdleTimeout)), isTrue);
    });

    test(
      'holder, walk-in operator and faculty can end; others only after timeout',
      () {
        final s = session();
        final soon = t0.add(const Duration(minutes: 5));
        final late = t0.add(const Duration(minutes: 25));
        expect(s.canEnd(uid: 'ana', faculty: false, now: soon), isTrue);
        expect(s.canEnd(uid: 'ben', faculty: false, now: soon), isFalse);
        expect(s.canEnd(uid: 'prof', faculty: true, now: soon), isTrue);
        expect(s.canEnd(uid: 'ben', faculty: false, now: late), isTrue);
        expect(
          s.endReasonFor(uid: 'ben', faculty: false, now: late),
          StationEndReason.timeout,
        );
        expect(
          s.endReasonFor(uid: 'ana', faculty: false, now: late),
          StationEndReason.ended,
        );
        final walk = session(
          holder: const StationHolder(
            kind: StationHolderKind.walkin,
            name: 'Juan',
            section: 'BSFi 2A',
          ),
        );
        expect(walk.canEnd(uid: 'ana', faculty: false, now: soon), isTrue);
      },
    );

    test('round-trips through the database shape', () {
      final parsed = StationSession.fromFirebase(defaultStationId, {
        'sessionId': 's1',
        'holderKind': 'walkin',
        'holderName': 'Juan',
        'section': 'BSFi 2A',
        'startedBy': 'ana',
        'startedAt': t0.millisecondsSinceEpoch,
        'lastActiveAt': t0.millisecondsSinceEpoch,
      });
      expect(parsed?.holder.label, 'Juan · BSFi 2A');
      expect(parsed?.holder.uid, isNull);
      expect(StationSession.fromFirebase(defaultStationId, {'x': 1}), isNull);
      expect(StationEndReason.parse('taken_over'), StationEndReason.takenOver);
    });
  });

  group('StationHolder.validate', () {
    test('walk-ins need name and section, accounts need a uid', () {
      expect(
        StationHolder.validate(
          kind: StationHolderKind.walkin,
          name: 'Juan',
          section: 'BSFi 2A',
        ),
        isNull,
      );
      expect(
        StationHolder.validate(kind: StationHolderKind.walkin, name: 'Juan'),
        isNotNull,
      );
      expect(
        StationHolder.validate(kind: StationHolderKind.account, name: 'Ana'),
        isNotNull,
      );
      expect(
        StationHolder.validate(
          kind: StationHolderKind.account,
          name: 'Ana',
          uid: 'ana',
          section: 'bad/section',
        ),
        isNotNull,
      );
    });
  });

  group('attribution stamp', () {
    test('credits the live holder', () {
      final stamp = RecordAttribution.stampFor(
        stationId: defaultStationId,
        current: session(),
        now: t0.add(const Duration(minutes: 3)),
      );
      expect(stamp['status'], 'attributed');
      expect(stamp['sessionId'], 's1');
      expect(stamp['holderUid'], 'ana');
      expect(stamp['section'], 'BSFi 2A');
    });

    test('is unclaimed when the station is free or the session timed out', () {
      for (final current in [null, session()]) {
        final stamp = RecordAttribution.stampFor(
          stationId: defaultStationId,
          current: current,
          now: t0.add(const Duration(minutes: 30)),
        );
        expect(stamp['status'], 'unclaimed');
        expect(stamp.containsKey('sessionId'), isFalse);
        expect(stamp.containsKey('holderName'), isFalse);
      }
    });
  });

  test('faculty list: unclaimed plus recent unstamped cloud captures', () {
    final now = t0.add(const Duration(days: 30));
    final rows = capturesNeedingFaculty(
      [
        capture('unclaimed', t0),
        capture('credited', t0),
        capture('recent-unstamped', now.subtract(const Duration(days: 2))),
        capture('old-unstamped', t0),
        capture('local', now, local: true),
      ],
      {
        'unclaimed': const RecordAttribution(
          kind: AttributionKind.captures,
          recordId: 'unclaimed',
          stationId: defaultStationId,
          status: AttributionStatus.unclaimed,
        ),
        'credited': const RecordAttribution(
          kind: AttributionKind.captures,
          recordId: 'credited',
          stationId: defaultStationId,
          status: AttributionStatus.attributed,
        ),
      },
      now,
    );
    expect(rows.map((e) => e.id), ['unclaimed', 'recent-unstamped']);
  });

  group('StationBar', () {
    Future<StreamController<StationSession?>> pump(
      WidgetTester tester, {
      required String uid,
      bool faculty = false,
      DateTime? now,
      List<String>? calls,
    }) async {
      final controller = StreamController<StationSession?>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StationBar(
              session: controller.stream,
              uid: uid,
              accountName: 'Me',
              faculty: faculty,
              clock: () => now ?? t0.add(const Duration(minutes: 1)),
              onStartMine: (section) async => calls?.add('mine:$section'),
              onStartWalkIn: (n, s) async => calls?.add('walkin:$n:$s'),
              onEnd: () async => calls?.add('end'),
              onHeartbeat: () async => calls?.add('heartbeat'),
              onOpenUnclaimed: () => calls?.add('unclaimed'),
            ),
          ),
        ),
      );
      return controller;
    }

    testWidgets('free station offers start and walk-in', (tester) async {
      final c = await pump(tester, uid: 'ana');
      c.add(null);
      await tester.pump();
      expect(find.text('Station free'), findsOneWidget);
      expect(find.text('Start my session'), findsOneWidget);
      expect(find.text('Walk-in'), findsOneWidget);
      expect(find.text('Unclaimed captures'), findsNothing);
      await c.close();
    });

    testWidgets('holder sees keep-alive and end', (tester) async {
      final calls = <String>[];
      final c = await pump(tester, uid: 'ana', calls: calls);
      c.add(session());
      await tester.pump();
      expect(find.text('You hold the station'), findsOneWidget);
      await tester.tap(find.text('End session'));
      await tester.pump();
      expect(calls, ['end']);
      await c.close();
    });

    testWidgets('others see take over; faculty also see end and unclaimed', (
      tester,
    ) async {
      final c = await pump(tester, uid: 'prof', faculty: true);
      c.add(session());
      await tester.pump();
      expect(find.text('Held by Ana · BSFi 2A'), findsOneWidget);
      expect(find.text('Take over'), findsOneWidget);
      expect(find.text('End'), findsOneWidget);
      expect(find.text('Unclaimed captures'), findsOneWidget);
      await c.close();
    });

    testWidgets('walk-in dialog requires a section then starts', (
      tester,
    ) async {
      final calls = <String>[];
      final c = await pump(tester, uid: 'ana', calls: calls);
      c.add(null);
      await tester.pump();
      await tester.tap(find.text('Walk-in'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('station-name')),
        'Juan',
      );
      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(find.text("Enter the walk-in's section."), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('station-section')),
        'BSFi 2A',
      );
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(calls, ['walkin:Juan:BSFi 2A']);
      await c.close();
    });

    testWidgets('timed-out session reads as timed out', (tester) async {
      final c = await pump(
        tester,
        uid: 'ben',
        now: t0.add(const Duration(minutes: 40)),
      );
      c.add(session());
      await tester.pump();
      expect(find.text('Ana · BSFi 2A: session timed out'), findsOneWidget);
      expect(find.text('Start my session'), findsOneWidget);
      await c.close();
    });
  });

  test('readings are credited to whoever held the station at that time', () {
    StationSessionLogEntry log(String id, int startMin, int? endMin) =>
        StationSessionLogEntry(
          sessionId: id,
          stationId: defaultStationId,
          holder: StationHolder(
            kind: StationHolderKind.account,
            uid: id,
            name: id,
          ),
          startedAt: t0.add(Duration(minutes: startMin)),
          endedAt: endMin == null ? null : t0.add(Duration(minutes: endMin)),
        );
    final sessions = [log('ana', 0, 30), log('ben', 30, null)];
    expect(
      holderAt(sessions, t0.add(const Duration(minutes: 10)))?.sessionId,
      'ana',
    );
    expect(
      holderAt(sessions, t0.add(const Duration(minutes: 45)))?.sessionId,
      'ben',
    );
    expect(holderAt(sessions, t0.subtract(const Duration(minutes: 1))), isNull);
    expect(
      holderAt([log('ana', 0, 30)], t0.add(const Duration(minutes: 31))),
      isNull,
    );
  });
}
