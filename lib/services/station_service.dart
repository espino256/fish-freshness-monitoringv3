import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import '../models/station.dart';

/// Realtime Database access for lab station sessions and record attribution.
///
/// The station's current session is a single node that the app replaces on
/// start / take over and removes on end. Every change is mirrored to the
/// append-only `/station_sessions` log in the same multi-path update so the
/// trail of who held the station (and why it ended) survives.
class StationService {
  StationService({
    FirebaseDatabase? database,
    this.stationId = defaultStationId,
  }) : _db = database ?? FirebaseDatabase.instance;

  final FirebaseDatabase _db;
  final String stationId;

  DatabaseReference get _current => _db.ref('stations/$stationId/current');

  Stream<StationSession?> watchCurrent() => _current.onValue.map(
    (event) => StationSession.fromFirebase(stationId, event.snapshot.value),
  );

  Future<StationSession?> readCurrent() async =>
      StationSession.fromFirebase(stationId, (await _current.get()).value);

  /// Starts a session for the signed-in account, taking over any session
  /// already running (the previous one is logged as taken over / timed out).
  Future<String> startForAccount({
    required String uid,
    required String name,
    String? section,
  }) => _start(
    startedBy: uid,
    holder: StationHolder(
      kind: StationHolderKind.account,
      uid: uid,
      name: name,
      section: section,
    ),
  );

  /// Starts a session for someone without an account. [startedBy] is the
  /// signed-in person who typed the walk-in's details.
  Future<String> startForWalkIn({
    required String startedBy,
    required String name,
    required String section,
  }) => _start(
    startedBy: startedBy,
    holder: StationHolder(
      kind: StationHolderKind.walkin,
      name: name,
      section: section,
    ),
  );

  Future<String> _start({
    required String startedBy,
    required StationHolder holder,
  }) async {
    final problem = StationHolder.validate(
      kind: holder.kind,
      name: holder.name,
      uid: holder.uid,
      section: holder.section,
    );
    if (problem != null) throw ArgumentError(problem);
    final sessionId = _db.ref('station_sessions').push().key;
    if (sessionId == null) throw StateError('Could not create a session ID.');
    final previous = await readCurrent();
    final now = DateTime.now().toUtc();
    final holderFields = holder.toFirebase();
    final updates = <String, Object?>{
      'stations/$stationId/current': {
        'sessionId': sessionId,
        ...holderFields,
        'startedBy': startedBy,
        'startedAt': ServerValue.timestamp,
        'lastActiveAt': ServerValue.timestamp,
      },
      'station_sessions/$sessionId': {
        'stationId': stationId,
        ...holderFields,
        'startedBy': startedBy,
        'startedAt': ServerValue.timestamp,
      },
      if (previous != null)
        ..._closeLog(
          previous.sessionId,
          endedBy: startedBy,
          reason: previous.isExpired(now)
              ? StationEndReason.timeout
              : StationEndReason.takenOver,
        ),
    };
    await _db.ref().update(updates);
    return sessionId;
  }

  /// Ends the current session. [faculty] lets admins end anyone's session.
  Future<void> end({required String uid, required bool faculty}) async {
    final current = await readCurrent();
    if (current == null) return;
    final now = DateTime.now().toUtc();
    if (!current.canEnd(uid: uid, faculty: faculty, now: now)) {
      throw StateError(
        'Only ${current.holder.name} or faculty can end this session. '
        'Use Take over to start your own.',
      );
    }
    await _db.ref().update({
      'stations/$stationId/current': null,
      ..._closeLog(
        current.sessionId,
        endedBy: uid,
        reason: current.endReasonFor(uid: uid, faculty: faculty, now: now),
      ),
    });
  }

  Map<String, Object?> _closeLog(
    String sessionId, {
    required String endedBy,
    required StationEndReason reason,
  }) => {
    'station_sessions/$sessionId/endedAt': ServerValue.timestamp,
    'station_sessions/$sessionId/endedBy': endedBy,
    'station_sessions/$sessionId/endReason': reason.wire,
  };

  /// Keeps the holder's session alive. Captures and pH saves already count;
  /// the station card calls this when the holder taps "I'm still here".
  Future<void> heartbeat() =>
      _current.child('lastActiveAt').set(ServerValue.timestamp);

  /// Stamps [recordId] with the current holder (or `unclaimed`) and bumps the
  /// session's activity. Attribution is best-effort: the record itself is
  /// already saved, and an unstamped recent capture still shows up in the
  /// faculty list, so failures are logged rather than surfaced as save errors.
  Future<RecordAttribution?> attribute({
    required AttributionKind kind,
    required String recordId,
    required String uid,
  }) async {
    try {
      final current = await readCurrent();
      final now = DateTime.now().toUtc();
      final stamp = RecordAttribution.stampFor(
        stationId: stationId,
        current: current,
        now: now,
      );
      final owner =
          current != null && !current.isExpired(now) && current.isOwnedBy(uid);
      await _db.ref().update({
        'attributions/${kind.path}/$recordId': {
          ...stamp,
          'attributedBy': uid,
          'attributedAt': ServerValue.timestamp,
        },
        if (owner)
          'stations/$stationId/current/lastActiveAt': ServerValue.timestamp,
      });
      return RecordAttribution.fromFirebase(kind, recordId, stamp);
    } on Object catch (error) {
      debugPrint('[AquaSense][STATION_ATTRIBUTION] failed ($error)');
      return null;
    }
  }

  Stream<Map<String, RecordAttribution>> watchAttributions(
    AttributionKind kind,
  ) => _db.ref('attributions/${kind.path}').onValue.map((event) {
    final value = event.snapshot.value;
    final out = <String, RecordAttribution>{};
    if (value is Map) {
      for (final e in value.entries) {
        final a = RecordAttribution.fromFirebase(
          kind,
          e.key.toString(),
          e.value,
        );
        if (a != null) out[a.recordId] = a;
      }
    }
    return out;
  });

  /// Faculty credit an unclaimed (or never stamped) record to [holder].
  Future<void> assign({
    required AttributionKind kind,
    required String recordId,
    required String facultyUid,
    required StationHolder holder,
    RecordAttribution? existing,
    String? sessionId,
  }) async {
    final problem = StationHolder.validate(
      kind: holder.kind,
      name: holder.name,
      uid: holder.uid,
      section: holder.section,
    );
    if (problem != null) throw ArgumentError(problem);
    await _db.ref('attributions/${kind.path}/$recordId').set({
      'stationId': existing?.stationId ?? stationId,
      'status': AttributionStatus.assigned.name,
      ...holder.toFirebase(),
      'sessionId': ?sessionId,
      'attributedBy': existing?.attributedBy ?? facultyUid,
      'attributedAt':
          existing?.attributedAt?.millisecondsSinceEpoch ??
          ServerValue.timestamp,
      'assignedBy': facultyUid,
      'assignedAt': ServerValue.timestamp,
    });
  }

  /// Recent sessions, newest first, for faculty to pick who to credit.
  Stream<List<StationSessionLogEntry>> watchRecentSessions({int limit = 100}) =>
      _db
          .ref('station_sessions')
          .orderByChild('startedAt')
          .limitToLast(limit)
          .onValue
          .map((event) {
            final value = event.snapshot.value;
            final rows = <StationSessionLogEntry>[];
            if (value is Map) {
              for (final e in value.entries) {
                final row = StationSessionLogEntry.fromFirebase(
                  e.key.toString(),
                  e.value,
                );
                if (row != null) rows.add(row);
              }
            }
            rows.sort((a, b) => b.startedAt.compareTo(a.startedAt));
            return rows;
          });
}
