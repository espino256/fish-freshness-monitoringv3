/// Lab station sessions: who currently holds the shared pH sensor + camera
/// station, and who gets credit for the records made while they hold it.
///
/// Realtime Database layout (see docs/LAB_STATION_SESSIONS.md):
///   /stations/{stationId}/current        the active session, absent when free
///   /station_sessions/{sessionId}        append-only session log
///   /attributions/{kind}/{recordId}      who a capture / pH record belongs to
library;

/// The single lab station. More can be added later without schema changes.
const defaultStationId = 'lab-1';

/// A session with no capture, pH save or heartbeat for this long is treated
/// as abandoned: anyone may end it (reason `timeout`) or start a new one.
/// Keep in sync with `stationTimeoutMs` in database.rules.json (1200000).
const stationIdleTimeout = Duration(minutes: 20);

final _sessionIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
final _sectionPattern = RegExp(r'^[A-Za-z0-9 _.\-]{1,40}$');

enum StationHolderKind {
  /// A student or faculty member signed in with their own account.
  account,

  /// A walk-in without an account; someone signed in typed name + section.
  walkin;

  static StationHolderKind? parse(Object? value) => switch (value) {
    'account' => account,
    'walkin' => walkin,
    _ => null,
  };
}

enum StationEndReason {
  ended,
  takenOver('taken_over'),
  timeout;

  const StationEndReason([this._wire]);
  final String? _wire;
  String get wire => _wire ?? name;

  static StationEndReason? parse(Object? value) {
    for (final r in values) {
      if (r.wire == value) return r;
    }
    return null;
  }
}

/// Who a record is credited to. Shared by the live station session and by
/// the attribution stamped on each record.
class StationHolder {
  const StationHolder({
    required this.kind,
    required this.name,
    this.uid,
    this.section,
  });

  final StationHolderKind kind;
  final String name;
  final String? uid;
  final String? section;

  String get label =>
      section == null || section!.isEmpty ? name : '$name · $section';

  /// Returns a user-facing problem, or null when the holder is valid.
  static String? validate({
    required StationHolderKind kind,
    required String name,
    String? uid,
    String? section,
  }) {
    final n = name.trim();
    if (n.isEmpty || n.length > 100) return 'Enter a name (1–100 characters).';
    final s = section?.trim() ?? '';
    if (kind == StationHolderKind.walkin) {
      if (uid != null) return 'A walk-in has no account.';
      if (s.isEmpty) return 'Enter the walk-in\'s section.';
    } else if (uid == null || uid.isEmpty) {
      return 'Sign in before starting a session.';
    }
    if (s.isNotEmpty && !_sectionPattern.hasMatch(s)) {
      return 'Section may use letters, numbers, spaces, . _ - (40 max).';
    }
    return null;
  }

  Map<String, Object> toFirebase() => {
    'holderKind': kind.name,
    'holderName': name.trim(),
    'holderUid': ?uid,
    if (section != null && section!.trim().isNotEmpty)
      'section': section!.trim(),
  };

  static StationHolder? fromFirebase(Map value) {
    final kind = StationHolderKind.parse(value['holderKind']);
    final name = value['holderName'];
    if (kind == null || name is! String || name.isEmpty) return null;
    final uid = value['holderUid'];
    final section = value['section'];
    return StationHolder(
      kind: kind,
      name: name,
      uid: uid is String ? uid : null,
      section: section is String ? section : null,
    );
  }
}

/// The active session on a station (`/stations/{id}/current`).
class StationSession {
  const StationSession({
    required this.stationId,
    required this.sessionId,
    required this.holder,
    required this.startedBy,
    required this.startedAt,
    required this.lastActiveAt,
  });

  final String stationId;
  final String sessionId;
  final StationHolder holder;
  final String startedBy;
  final DateTime startedAt;
  final DateTime lastActiveAt;

  bool isExpired(DateTime now) =>
      now.difference(lastActiveAt) >= stationIdleTimeout;

  /// The holder (or whoever started a walk-in session) is "in charge".
  bool isOwnedBy(String uid) => holder.uid == uid || startedBy == uid;

  /// Ending normally is for the person in charge or faculty. Anyone may clear
  /// an expired session. Taking over is a separate, always-allowed action.
  bool canEnd({
    required String uid,
    required bool faculty,
    required DateTime now,
  }) => faculty || isOwnedBy(uid) || isExpired(now);

  /// Reason to record when [uid] ends this session normally.
  StationEndReason endReasonFor({
    required String uid,
    required bool faculty,
    required DateTime now,
  }) => !isOwnedBy(uid) && !faculty && isExpired(now)
      ? StationEndReason.timeout
      : StationEndReason.ended;

  static StationSession? fromFirebase(String stationId, Object? value) {
    if (value is! Map) return null;
    final holder = StationHolder.fromFirebase(value);
    final sessionId = value['sessionId'];
    final startedBy = value['startedBy'];
    final startedAt = value['startedAt'];
    final lastActiveAt = value['lastActiveAt'];
    if (holder == null ||
        sessionId is! String ||
        !_sessionIdPattern.hasMatch(sessionId) ||
        startedBy is! String ||
        startedAt is! num ||
        lastActiveAt is! num) {
      return null;
    }
    return StationSession(
      stationId: stationId,
      sessionId: sessionId,
      holder: holder,
      startedBy: startedBy,
      startedAt: DateTime.fromMillisecondsSinceEpoch(
        startedAt.toInt(),
        isUtc: true,
      ),
      lastActiveAt: DateTime.fromMillisecondsSinceEpoch(
        lastActiveAt.toInt(),
        isUtc: true,
      ),
    );
  }
}

/// Which family of record an attribution belongs to. The record keeps its
/// own ID; the attribution lives at `/attributions/{kind.path}/{recordId}`.
enum AttributionKind {
  /// In-app photo inspections (`/visual_inspections`).
  captures,

  /// pH values a person recorded (`/measurement_history`).
  measurements,

  /// Raw ESP32 readings (`/readings`); stamped by the server function only.
  readings;

  String get path => name;
}

enum AttributionStatus {
  /// Credited automatically to the session holder at save time.
  attributed,

  /// Saved while nobody held the station; waiting for faculty.
  unclaimed,

  /// Credited by faculty after the fact.
  assigned;

  static AttributionStatus? parse(Object? value) {
    for (final s in values) {
      if (s.name == value) return s;
    }
    return null;
  }
}

class RecordAttribution {
  const RecordAttribution({
    required this.kind,
    required this.recordId,
    required this.stationId,
    required this.status,
    this.sessionId,
    this.holder,
    this.attributedAt,
    this.attributedBy,
    this.assignedBy,
    this.assignedAt,
  });

  final AttributionKind kind;
  final String recordId;
  final String stationId;
  final AttributionStatus status;
  final String? sessionId;
  final StationHolder? holder;
  final DateTime? attributedAt;
  final String? attributedBy;
  final String? assignedBy;
  final DateTime? assignedAt;

  bool get needsFaculty => status == AttributionStatus.unclaimed;

  /// The attribution to stamp on a record saved at [now] on a station whose
  /// current session is [current] (null when nobody holds it).
  static Map<String, Object> stampFor({
    required String stationId,
    required StationSession? current,
    required DateTime now,
  }) {
    final active = current != null && !current.isExpired(now);
    return {
      'stationId': stationId,
      'status':
          (active ? AttributionStatus.attributed : AttributionStatus.unclaimed)
              .name,
      if (active) 'sessionId': current.sessionId,
      if (active) ...current.holder.toFirebase(),
    };
  }

  static RecordAttribution? fromFirebase(
    AttributionKind kind,
    String recordId,
    Object? value,
  ) {
    if (value is! Map) return null;
    final status = AttributionStatus.parse(value['status']);
    final stationId = value['stationId'];
    if (status == null || stationId is! String) return null;
    DateTime? time(Object? v) => v is num
        ? DateTime.fromMillisecondsSinceEpoch(v.toInt(), isUtc: true)
        : null;
    final sessionId = value['sessionId'];
    final attributedBy = value['attributedBy'];
    final assignedBy = value['assignedBy'];
    return RecordAttribution(
      kind: kind,
      recordId: recordId,
      stationId: stationId,
      status: status,
      sessionId: sessionId is String ? sessionId : null,
      holder: StationHolder.fromFirebase(value),
      attributedAt: time(value['attributedAt']),
      attributedBy: attributedBy is String ? attributedBy : null,
      assignedBy: assignedBy is String ? assignedBy : null,
      assignedAt: time(value['assignedAt']),
    );
  }
}

/// One row of `/station_sessions`, used for the history list and as the
/// pick-list when faculty assign an unclaimed capture.
class StationSessionLogEntry {
  const StationSessionLogEntry({
    required this.sessionId,
    required this.stationId,
    required this.holder,
    required this.startedAt,
    this.endedAt,
    this.endReason,
  });

  final String sessionId;
  final String stationId;
  final StationHolder holder;
  final DateTime startedAt;
  final DateTime? endedAt;
  final StationEndReason? endReason;

  static StationSessionLogEntry? fromFirebase(String id, Object? value) {
    if (value is! Map) return null;
    final holder = StationHolder.fromFirebase(value);
    final stationId = value['stationId'];
    final startedAt = value['startedAt'];
    final endedAt = value['endedAt'];
    if (holder == null || stationId is! String || startedAt is! num) {
      return null;
    }
    return StationSessionLogEntry(
      sessionId: id,
      stationId: stationId,
      holder: holder,
      startedAt: DateTime.fromMillisecondsSinceEpoch(
        startedAt.toInt(),
        isUtc: true,
      ),
      endedAt: endedAt is num
          ? DateTime.fromMillisecondsSinceEpoch(endedAt.toInt(), isUtc: true)
          : null,
      endReason: StationEndReason.parse(value['endReason']),
    );
  }
}

/// Who held [stationId] at [time], from the session log, or null when the
/// station was free (or the session had already timed out). Raw ESP32 pH
/// readings are credited this way in the app, so no server job is needed.
StationSessionLogEntry? holderAt(
  Iterable<StationSessionLogEntry> sessions,
  DateTime time, {
  String stationId = defaultStationId,
}) {
  StationSessionLogEntry? best;
  for (final s in sessions) {
    if (s.stationId != stationId || time.isBefore(s.startedAt)) continue;
    final end = s.endedAt;
    if (end != null && !time.isBefore(end)) continue;
    // Overlaps only happen in a take-over race; the later session wins.
    if (best == null || s.startedAt.isAfter(best.startedAt)) best = s;
  }
  return best;
}
