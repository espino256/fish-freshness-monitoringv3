import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/fish_sample.dart';
import '../core/config/supabase_config.dart';
import '../models/inspection_entry.dart';
import '../models/ph_measurement.dart';
import '../models/telemetry.dart';
import '../models/visual_inspection_history.dart';
import 'cloud_history_service.dart';
import 'local_history_store.dart';
import 'ph_measurement_history_service.dart';
import 'firestore_sync_coordinator.dart';
import 'firestore_sync_service.dart';
import 'sensor_monitor.dart';
import 'pending_inspection_store.dart';
import 'supabase_storage_service.dart';

/// Result of saving a record.
class SaveOutcome {
  const SaveOutcome({
    required this.id,
    required this.cloud,
    required this.message,
  });
  final String id;

  /// True when the record reached the cloud, false when stored on-device.
  final bool cloud;
  final String message;
}

typedef CloudPhSaver =
    Future<PhMeasurementSaveResult> Function({
      required double ph,
      required String status,
      required String fishId,
      required String source,
      Telemetry? liveReading,
    });

/// Single source of truth for the signed-in workspace. It listens to every
/// telemetry / history stream once and merges cloud and on-device records so
/// the dashboard, history and inspection pages always agree.
class WorkspaceData extends ChangeNotifier {
  WorkspaceData({
    required Stream<List<Telemetry>> live,
    required Stream<List<Telemetry>> readings,
    Stream<List<PhMeasurementRecord>>? confirmed,
    Stream<List<VisualInspectionHistoryRecord>>? visual,
    Stream<List<VisualAnalysisRecord>>? analyses,
    LocalHistoryStore? localStore,
    this.cloudInspectionSaver,
    this.cloudPhSaver,
    this.canWriteCloud = false,
    this.simulated = false,
    this.sensorMonitor,
    this.monitoringEnabled = true,
    this.ownerUid,
    this.isCurrentOwner,
    PendingInspectionStore? pendingStore,
  }) : _local = localStore ?? LocalHistoryStore(ownerUid: ownerUid),
       _pendingStore = pendingStore ?? PendingInspectionStore(),
       _liveStream = live,
       _readingsStream = readings {
    sensorMonitor?.addListener(_monitorChanged);
    sensorMonitor?.setEnabled(monitoringEnabled);
    if (monitoringEnabled) _startSensors();
    if (confirmed != null) {
      _listen<PhMeasurementRecord>(
        confirmed,
        (rows) => _cloudPh = rows,
        (e) => confirmedError = e,
        () {},
      );
    }
    if (visual != null) {
      _listen<VisualInspectionHistoryRecord>(
        visual,
        (rows) => _cloudVisual = rows,
        (e) => visualError = e,
        () {},
      );
    }
    if (analyses != null) {
      _listen<VisualAnalysisRecord>(
        analyses,
        (rows) => _cloudLegacy = rows,
        (e) => analysesError = e,
        () {},
      );
    }
    _localLoad = _loadLocal();
  }

  final LocalHistoryStore _local;
  final PendingInspectionStore _pendingStore;
  final String? ownerUid;
  final bool Function()? isCurrentOwner;
  List<PendingInspection> _pending = [];
  final Set<String> _confirmedInspectionIds = {};
  Object? synchronizationError;
  String get synchronizationProblem => !SupabaseConfig.isValid
      ? 'This build needs valid SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY. Rebuild using the AquaSense launch script.'
      : 'Check your connection, email verification and cloud permissions, then retry. Pending evidence is retained.';
  String? synchronizationStatus;
  int mirrorPendingCount = 0;
  int get pendingInspectionCount => _pending.length;
  bool isPendingInspection(String id) => _pending.any((item) => item.id == id);
  late final Future<void> _localLoad;
  final Future<String> Function(InspectionDraft draft)? cloudInspectionSaver;
  final CloudPhSaver? cloudPhSaver;
  final bool simulated;
  final SensorMonitor? sensorMonitor;
  final Stream<List<Telemetry>> _liveStream, _readingsStream;
  final List<StreamSubscription<Object?>> _sensorSubscriptions = [];
  bool monitoringEnabled;
  bool _savingPh = false;
  bool _savingInspection = false;
  final Set<String> _recordedLive = {};
  final List<Telemetry> _sessionFish = [];
  void _monitorChanged() {
    final monitor = sensorMonitor!;
    liveReady = monitor.fishReady;
    liveError = monitor.error;
    if (!monitor.access.fish) {
      _readings = const [];
      _sessionFish.clear();
    }
    if (monitor.state == SensorState.online && monitor.fish != null) {
      final row = monitor.fish!;
      if (!_sessionFish.any(
        (r) => r.deviceId == row.deviceId && r.timestamp == row.timestamp,
      )) {
        _sessionFish.add(row);
        if (_sessionFish.length > 1000) _sessionFish.removeAt(0);
      }
    }
    _changed();
  }

  void _startSensors() {
    if (sensorMonitor == null) {
      _listen<Telemetry>(
        _liveStream,
        (rows) {
          _live = rows;
          liveError = null;
        },
        (e) {
          _live = const [];
          liveError = e;
        },
        () => liveReady = true,
        sensor: true,
      );
    }
    _listen<Telemetry>(
      _readingsStream,
      (rows) {
        _readings = rows;
        readingsError = null;
      },
      (e) {
        _readings = const [];
        readingsError = e;
      },
      () => readingsReady = true,
      sensor: true,
    );
  }

  void setMonitoringEnabled(bool enabled) {
    if (monitoringEnabled == enabled) return;
    monitoringEnabled = enabled;
    for (final s in _sensorSubscriptions) {
      unawaited(s.cancel());
    }
    _sensorSubscriptions.clear();
    _live = const [];
    liveReady = readingsReady = false;
    liveError = readingsError = null;
    sensorMonitor?.setEnabled(enabled);
    if (enabled) _startSensors();
    _changed();
  }

  void refreshSensorFeed() {
    for (final s in _sensorSubscriptions) {
      unawaited(s.cancel());
    }
    _sensorSubscriptions.clear();
    _live = const [];
    liveError = readingsError = null;
    liveReady = readingsReady = false;
    sensorMonitor?.refresh();
    if (monitoringEnabled) _startSensors();
    _changed();
  }

  DateTime get sensorNow => sensorMonitor?.now ?? DateTime.now().toUtc();
  Telemetry? get currentFish {
    if (!monitoringEnabled || simulated || liveError != null) return null;
    if (sensorMonitor != null && sensorMonitor!.state != SensorState.online) {
      return null;
    }
    final row = sensorMonitor != null
        ? sensorMonitor!.fish
        : live.isEmpty
        ? null
        : live.reduce((a, b) => a.timestamp.isAfter(b.timestamp) ? a : b);
    return row != null && row.stableFish && !row.isStale(sensorNow)
        ? row
        : null;
  }

  /// Set from the account role; local saving works regardless.
  bool canWriteCloud;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  bool _disposed = false;

  List<Telemetry> _live = const [];
  List<Telemetry> _readings = const [];
  List<PhMeasurementRecord> _cloudPh = const [];
  List<VisualInspectionHistoryRecord> _cloudVisual = const [];
  List<VisualAnalysisRecord> _cloudLegacy = const [];
  List<InspectionEntry> _localInspections = const [];
  List<PhMeasurementRecord> _localPh = const [];

  Object? liveError, readingsError, confirmedError, visualError, analysesError;
  bool liveReady = false, readingsReady = false;

  List<Telemetry>? _validLive, _validReadings;
  List<InspectionEntry>? _inspections;
  List<PhMeasurementRecord>? _confirmed;

  void _listen<T>(
    Stream<List<T>> stream,
    void Function(List<T> rows) onRows,
    void Function(Object error) onError,
    void Function() onReady, {
    bool sensor = false,
  }) {
    (sensor ? _sensorSubscriptions : _subscriptions).add(
      stream.listen(
        (rows) {
          if (_disposed || sensor && !monitoringEnabled) return;
          onRows(rows);
          onReady();
          _changed();
        },
        onError: (Object error) {
          if (_disposed || sensor && !monitoringEnabled) return;
          onError(error);
          onReady();
          _changed();
        },
      ),
    );
  }

  void _changed() {
    _validLive = _validReadings = null;
    _inspections = null;
    _confirmed = null;
    if (!_disposed) notifyListeners();
  }

  Future<void> _loadLocal() async {
    try {
      _localInspections = await _local.loadInspections();
      _localPh = await _local.loadMeasurements();
    } on Object {
      _localInspections = const [];
      _localPh = const [];
    }
    if (ownerUid != null) {
      try {
        _pending = await _pendingStore.load(ownerUid!);
      } on Object catch (error) {
        synchronizationError = error;
      }
    }
    _changed();
  }

  /// Live ESP32 telemetry records that passed validation.
  List<Telemetry> get live => _validLive ??= [
    for (final r in (sensorMonitor?.fishRows ?? _live))
      if (monitoringEnabled &&
          (sensorMonitor?.selectedDevice == null ||
              r.deviceId == sensorMonitor!.selectedDevice))
        if (r.hasValidSensorValues) r,
  ];

  /// Stored sensor readings, newest first.
  List<Telemetry> get readings => _validReadings ??= [
    for (final r in [
      ..._readings,
      ..._sessionFish.where(
        (live) => !_readings.any(
          (r) => r.deviceId == live.deviceId && r.timestamp == live.timestamp,
        ),
      ),
    ])
      if (r.hasValidSensorValues &&
          (sensorMonitor?.selectedDevice == null ||
              r.deviceId == sensorMonitor!.selectedDevice))
        r,
  ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));

  /// Most recent live record, falling back to the newest stored reading.
  Telemetry? get latest {
    if (!monitoringEnabled) return null;
    if (sensorMonitor != null) return sensorMonitor!.fish;
    if (live.isNotEmpty) {
      return live.reduce((a, b) => a.timestamp.isAfter(b.timestamp) ? a : b);
    }
    return readings.isEmpty ? null : readings.first;
  }

  List<InspectionEntry> get inspections => _inspections ??= [
    for (final r in _cloudVisual)
      if (!isPendingInspection(r.id) || _confirmedInspectionIds.contains(r.id))
        InspectionEntry.fromVisual(r),
    for (final r in _cloudLegacy) InspectionEntry.fromLegacy(r),
    ..._localInspections.where((e) => !_cloudVisual.any((r) => r.id == e.id)),
    for (final item in _pending)
      if (!_cloudVisual.any((r) => r.id == item.id) ||
          !_confirmedInspectionIds.contains(item.id))
        _pendingEntry(item),
  ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));

  List<PhMeasurementRecord> get confirmedPh =>
      _confirmed ??= [..._cloudPh, ..._localPh]
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

  int get localRecordCount =>
      _localInspections.length + _localPh.length + _pending.length;

  InspectionEntry _pendingEntry(PendingInspection item) => InspectionEntry(
    id: item.id,
    fishId: item.draft.fishId,
    part: item.draft.part,
    result: item.draft.result,
    timestamp: item.createdAt,
    local: !_confirmedInspectionIds.contains(item.id),
    ownerUid: item.uid,
    thumb: item.draft.thumb ?? item.draft.imageBytes,
    model: item.draft.model.version,
    notes: item.draft.evidenceNotes,
    ph: item.draft.ph,
    measurementId: item.draft.measurement?.id,
    imageSource: item.draft.imageSource,
    syncStatus: _confirmedInspectionIds.contains(item.id)
        ? 'Saved to cloud. Firestore recovery pending.'
        : 'Saved locally — pending synchronization',
  );

  /// Called after sign-in, on app resume, periodically online, and by Retry.
  /// Permission/network errors retain every item and its original identity.
  Future<void> retryPendingInspections() async {
    await _localLoad;
    if (_savingInspection ||
        _disposed ||
        !canWriteCloud ||
        cloudInspectionSaver == null ||
        isCurrentOwner?.call() == false) {
      return;
    }
    _savingInspection = true;
    try {
      for (final item in _pending.toList()) {
        if (_disposed || isCurrentOwner?.call() == false) {
          break;
        }
        try {
          await _uploadPending(item);
        } on Object catch (error) {
          synchronizationError = error;
          synchronizationStatus = 'Cloud save failed — Retry';
        }
      }
    } finally {
      _savingInspection = false;
      _changed();
    }
  }

  Future<String> _uploadPending(
    PendingInspection item, {
    void Function(String)? onStatus,
  }) async {
    if (isCurrentOwner?.call() == false) {
      throw StateError('Sign in to the owning account.');
    }
    var mirrorRecoveryMissing = false;
    final draft = InspectionDraft.fromPendingJson(
      item.draft.toPendingJson(),
      id: item.id,
      onStatus: (message) {
        if (message.contains('retry could not be stored')) {
          mirrorRecoveryMissing = true;
        }
        synchronizationStatus = message;
        onStatus?.call(message);
        _changed();
      },
    );
    final id = await cloudInspectionSaver!(draft);
    if (id != item.id) {
      throw StateError(
        'Cloud inspection ID did not match the pending inspection.',
      );
    }
    _confirmedInspectionIds.add(id);
    try {
      mirrorPendingCount = await FirestoreSyncService.pendingCount(item.uid);
    } on Object {
      // The primary save is confirmed. Keep an independent retry reference
      // when the mirror queue cannot be read; do not report the primary lost.
      mirrorRecoveryMissing = true;
      synchronizationStatus =
          'Saved to cloud. Firestore retry queue needs recovery.';
    }
    if (!mirrorRecoveryMissing) {
      try {
        await _pendingStore.removeConfirmed(item.uid, item.id);
        _pending = _pending.where((p) => p.id != id).toList();
      } on Object {
        synchronizationStatus = 'Saved to cloud. Local retry cleanup pending.';
      }
    }
    synchronizationError = null;
    _changed();
    return id;
  }

  bool get loading => !liveReady || !readingsReady;

  String _failureReason(Object error) {
    final text = error.toString().toLowerCase();
    if (text.contains('permission') || text.contains('denied')) {
      return 'the account has no write permission';
    }
    return 'the database could not be reached';
  }

  Future<SaveOutcome> saveInspection(InspectionDraft draft) async {
    draft.validate();
    if (_savingInspection) {
      throw StateError('An inspection is already being saved.');
    }
    _savingInspection = true;
    try {
      return await _saveInspection(draft);
    } finally {
      _savingInspection = false;
    }
  }

  Future<SaveOutcome> _saveInspection(InspectionDraft draft) async {
    await _localLoad;
    if (ownerUid != null && !simulated) {
      if (isCurrentOwner?.call() == false) {
        throw StateError('The account changed. Sign in again.');
      }
      final bytes = draft.imageBytes;
      if (bytes == null) throw StateError('Select an image before saving.');
      // Validate before persisting. The outbox retains the source image; upload
      // converts those exact bytes deterministically to JPEG on each retry.
      SupabaseStorageService.prepareImage(bytes);
      final id =
          draft.inspectionId ??
          'inspection-${DateTime.now().microsecondsSinceEpoch}';
      final frozen = InspectionDraft.fromPendingJson(
        draft.toPendingJson(),
        id: id,
      );
      final candidate = PendingInspection(
        ownerUid!,
        id,
        frozen,
        DateTime.now().toUtc(),
      );
      await _pendingStore.put(candidate);
      _pending = await _pendingStore.load(ownerUid!);
      final item = _pending.firstWhere((p) => p.id == id);
      _changed();
      if (canWriteCloud && cloudInspectionSaver != null) {
        try {
          await _uploadPending(item, onStatus: draft.onStatus);
          return SaveOutcome(
            id: id,
            cloud: true,
            message: synchronizationStatus ?? 'Saved to cloud',
          );
        } on Object catch (error) {
          synchronizationError = error;
        }
      }
      synchronizationStatus =
          'Saved locally — pending synchronization. Cloud save failed — Retry from History.';
      _changed();
      return SaveOutcome(id: id, cloud: false, message: synchronizationStatus!);
    }
    final measurement = draft.measurement;
    if (measurement != null &&
        !confirmedPh.any(
          (m) =>
              m.id == measurement.id &&
              m.ph == measurement.ph &&
              m.source == measurement.source &&
              m.timestamp == measurement.timestamp &&
              m.fishOrSessionId == draft.fishId.trim(),
        )) {
      throw StateError(
        'The linked pH measurement is no longer available in recorded history.',
      );
    }
    if (draft.inspectionId != null) {
      for (final entry in _localInspections) {
        if (entry.id == draft.inspectionId) {
          return SaveOutcome(
            id: entry.id,
            cloud: false,
            message: 'Inspection already saved on this device.',
          );
        }
      }
    }
    final saver = cloudInspectionSaver;
    if (canWriteCloud && saver != null) {
      // Propagate cloud failures so the active camera screen keeps the source
      // bytes and exposes retry instead of marking the inspection saved.
      final id = await saver(draft);
      return SaveOutcome(
        id: id,
        cloud: true,
        message: 'Primary inspection record saved to Realtime Database.',
      );
    }
    final entry = InspectionEntry(
      id:
          draft.inspectionId ??
          'local-${DateTime.now().microsecondsSinceEpoch}',
      fishId: draft.fishId.trim(),
      part: draft.part,
      result: draft.result,
      timestamp: DateTime.now().toUtc(),
      confidence: draft.confidence,
      ph: draft.ph,
      model: '${draft.model.version} · ${draft.part.label}',
      local: true,
      thumb: draft.thumb,
      meanHue: draft.measurements?.meanHue,
      width: draft.width,
      height: draft.height,
      notes: draft.evidenceNotes,
      measurementId: draft.measurement?.id,
      imageSource: draft.imageSource,
    );
    await _local.addInspection(entry);
    _localInspections = [entry, ..._localInspections];
    _changed();
    return SaveOutcome(
      id: entry.id,
      cloud: false,
      message:
          'Inspection saved on this device. Cloud history needs an '
          'verified human account with completed account setup.',
    );
  }

  Future<SaveOutcome> savePh({
    required double ph,
    required String status,
    required String fishId,
    required String source,
    Telemetry? liveReading,
  }) async {
    if (_savingPh) throw StateError('A measurement is already being saved.');
    final session = fishId.trim();
    if (!RegExp(r'^[A-Za-z0-9 _.-]{1,100}$').hasMatch(session)) {
      throw ArgumentError(
        'Use 1–100 letters, numbers, spaces, underscores, dots or hyphens for the fish / session ID.',
      );
    }
    if (!ph.isFinite || ph < 0 || ph > 14) {
      throw ArgumentError('Enter a pH between 0 and 14.');
    }
    String? liveKey;
    if (source != 'Manual Entry') {
      final current = currentFish;
      if (current == null ||
          liveReading == null ||
          current.deviceId != liveReading.deviceId ||
          current.timestamp != liveReading.timestamp ||
          current.ph != ph) {
        throw StateError(
          'Live recording requires a current, stable fish reading. Diagnostic and legacy readings are ineligible.',
        );
      }
      liveKey =
          '${current.deviceId}:${current.timestamp.millisecondsSinceEpoch}:$session';
      if (_recordedLive.contains(liveKey)) {
        throw StateError(
          'This sensor reading is already recorded for this fish / session.',
        );
      }
    }
    _savingPh = true;
    try {
      final result = await _savePh(
        ph: ph,
        status: status,
        fishId: session,
        source: source,
        liveReading: liveReading,
      );
      if (liveKey != null) _recordedLive.add(liveKey);
      return result;
    } finally {
      _savingPh = false;
    }
  }

  Future<SaveOutcome> _savePh({
    required double ph,
    required String status,
    required String fishId,
    required String source,
    Telemetry? liveReading,
  }) async {
    await _localLoad;
    if (liveReading != null &&
        (currentFish?.deviceId != liveReading.deviceId ||
            currentFish?.timestamp != liveReading.timestamp)) {
      throw StateError(
        'The selected fish reading changed or became stale. Review the current reading and retry.',
      );
    }
    if (liveReading != null &&
        confirmedPh.any(
          (r) =>
              r.fishOrSessionId == fishId &&
              r.deviceId == liveReading.deviceId &&
              r.capturedAt == liveReading.timestamp,
        )) {
      throw StateError(
        'This sensor reading is already recorded for this fish / session.',
      );
    }
    String? cloudProblem;
    final saver = cloudPhSaver;
    if (canWriteCloud && saver != null) {
      try {
        final result = await saver(
          ph: ph,
          status: status,
          fishId: fishId,
          source: source,
          liveReading: liveReading,
        );
        return SaveOutcome(
          id: result.id,
          cloud: true,
          message: switch (result.firestoreSync) {
            FirestoreSyncResult.completed =>
              'Primary pH measurement saved to Realtime Database. Firestore synchronization completed.',
            FirestoreSyncResult.pending =>
              'Primary pH measurement saved to Realtime Database. Firestore synchronization pending.',
            FirestoreSyncResult.pendingAdminReconciliation =>
              'Primary pH measurement saved to Realtime Database. Authorized Firestore reconciliation is pending.',
            FirestoreSyncResult.failed =>
              'Primary pH measurement saved to Realtime Database. Firestore synchronization failed; retry could not be stored.',
          },
        );
      } on Object catch (error) {
        cloudProblem = _failureReason(error);
      }
    }
    final record = PhMeasurementRecord(
      id: 'local-${DateTime.now().microsecondsSinceEpoch}',
      fishOrSessionId: fishId.trim(),
      ph: ph,
      status: status.trim().toUpperCase(),
      source: source,
      timestamp: DateTime.now().toUtc(),
      local: true,
      deviceId: liveReading?.deviceId,
      capturedAt: liveReading?.timestamp,
    );
    await _local.addMeasurement(record);
    _localPh = [record, ..._localPh];
    _changed();
    return SaveOutcome(
      id: record.id,
      cloud: false,
      message: cloudProblem == null
          ? 'Measurement saved on this device. Cloud history needs an '
                'verified human account with completed account setup.'
          : 'Measurement saved on this device because $cloudProblem.',
    );
  }

  Future<void> deleteLocalInspection(String id) async {
    await _localLoad;
    await _local.deleteInspection(id);
    _localInspections = [
      for (final e in _localInspections)
        if (e.id != id) e,
    ];
    _changed();
  }

  Future<void> deleteLocalPh(String id) async {
    await _localLoad;
    await _local.deleteMeasurement(id);
    _localPh = [
      for (final e in _localPh)
        if (e.id != id) e,
    ];
    _changed();
  }

  Future<void> clearLocal() async {
    await _localLoad;
    await _local.clearAll();
    _localInspections = const [];
    _localPh = const [];
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    sensorMonitor?.removeListener(_monitorChanged);
    sensorMonitor?.dispose();
    for (final s in _sensorSubscriptions) {
      unawaited(s.cancel());
    }
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    super.dispose();
  }
}
