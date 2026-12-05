import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import '../models/sensor_diagnostic.dart';
import '../models/telemetry.dart';
import 'sensor_diagnostics_repository.dart';

enum SensorState {
  online('ONLINE'),
  diagnostic('DIAGNOSTIC ACTIVE'),
  standby('STANDBY'),
  stale('STALE'),
  noData('NO DATA'),
  offline('OFFLINE'),
  unknown('UNKNOWN'),
  error('ERROR');

  const SensorState(this.label);
  final String label;
}

class SensorAccess {
  const SensorAccess(this.uid, this.fish, this.diagnostics);
  final String? uid;
  final bool fish, diagnostics;

  factory SensorAccess.claims(
    String uid,
    bool verified,
    Map<String, dynamic> claims,
  ) {
    final role = claims['app_role'] ?? claims['role'];
    final human =
        !const {'ph_device', 'camera_device'}.contains(claims['app_role']) &&
        !const {'ph_device', 'camera_device'}.contains(claims['role']);
    return SensorAccess(
      uid,
      verified &&
          human &&
          const {'admin', 'inspector', 'consumer', 'vendor'}.contains(role),
      DiagnosticAccess.permits(verified, claims),
    );
  }
}

class SensorSnapshot {
  const SensorSnapshot(this.fish, this.diagnostics, this.now);
  final Object? fish, diagnostics;
  final DateTime now;
}

/// Read-only: no remote commands, credentials, or diagnostic history writes.
abstract class SensorSource {
  Stream<SensorAccess> watchAccess();
  Stream<bool> watchConnected();
  Stream<int> watchOffset();
  Stream<Object?> watchFish();
  Stream<Object?> watchDiagnostics();
  Future<SensorSnapshot> probe({required bool diagnostics});
}

class FirebaseSensorSource implements SensorSource {
  FirebaseSensorSource({FirebaseAuth? auth, FirebaseDatabase? database})
    : _auth = auth ?? FirebaseAuth.instance,
      _db = database ?? FirebaseDatabase.instance;
  final FirebaseAuth _auth;
  final FirebaseDatabase _db;

  Future<SensorAccess> _access(User? user) async {
    if (user == null) return const SensorAccess(null, false, false);
    final token = await user.getIdTokenResult();
    if (_auth.currentUser?.uid != user.uid) {
      throw StateError('Authentication changed.');
    }
    final claims = token.claims ?? <String, dynamic>{};
    return SensorAccess.claims(
      user.uid,
      user.emailVerified && claims['email_verified'] == true,
      claims,
    );
  }

  @override
  Stream<SensorAccess> watchAccess() =>
      _auth.idTokenChanges().asyncMap(_access);
  @override
  Stream<bool> watchConnected() =>
      _db.ref('.info/connected').onValue.map((e) => e.snapshot.value == true);
  @override
  Stream<int> watchOffset() => _db
      .ref('.info/serverTimeOffset')
      .onValue
      .map((e) => (e.snapshot.value as num?)?.toInt() ?? 0);
  @override
  Stream<Object?> watchFish() =>
      _db.ref('telemetry').onValue.map((e) => e.snapshot.value);
  @override
  Stream<Object?> watchDiagnostics() =>
      _db.ref('sensor_tests').onValue.map((e) => e.snapshot.value);

  @override
  Future<SensorSnapshot> probe({required bool diagnostics}) async {
    final access = await _access(_auth.currentUser);
    if (!access.fish) throw const DiagnosticPermissionException();
    // .get can return cached data; require a current SDK connection first.
    await watchConnected()
        .timeout(const Duration(seconds: 8))
        .firstWhere((v) => v);
    final snapshots = await Future.wait([
      _db.ref('telemetry').get(),
      if (diagnostics && access.diagnostics) _db.ref('sensor_tests').get(),
      // .info is SDK-local metadata; get() queries the server data tree on web.
      // Put the timeout on the stream so a timeout also cancels its listener.
      _db
          .ref('.info/serverTimeOffset')
          .onValue
          .timeout(const Duration(seconds: 8))
          .first
          .then((event) => event.snapshot),
    ]);
    if (_auth.currentUser?.uid != access.uid) {
      throw StateError('Authentication changed.');
    }
    final offset = (snapshots.last.value as num?)?.toInt() ?? 0;
    return SensorSnapshot(
      snapshots.first.value,
      diagnostics && access.diagnostics ? snapshots[1].value : null,
      DateTime.now().toUtc().add(Duration(milliseconds: offset)),
    );
  }
}

class SensorMonitor extends ChangeNotifier {
  SensorMonitor(
    this.source, {
    DateTime Function()? clock,
    bool autoTick = true,
    this.enabled = true,
    this.selectedDevice,
  }) : _clock = clock ?? DateTime.now {
    _auth = source.watchAccess().listen(
      _authorize,
      onError: (Object e) {
        _stop();
        access = const SensorAccess(null, false, false);
        error = 'Authentication could not be verified. Sign in and retry.';
        _notify();
      },
    );
    if (autoTick) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    }
  }
  final SensorSource source;
  final DateTime Function() _clock;
  StreamSubscription<SensorAccess>? _auth;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  Timer? _timer;
  bool _disposed = false;
  int _epoch = 0, _offset = 0;
  int _retryAttempt = 0;
  DateTime? _retryAt;
  SensorAccess access = const SensorAccess(null, false, false);
  bool enabled, fishReady = false, diagnosticsReady = false, testing = false;
  bool? databaseConnected;
  String? selectedDevice, error, testResult;
  Map<String, Telemetry> _fish = {};
  Map<String, SensorDiagnostic> _diagnostics = {};
  Set<String> _badFish = {}, _badDiagnostics = {};
  DateTime get now => _clock().toUtc().add(Duration(milliseconds: _offset));
  List<String> get devices => {
    ..._fish.keys,
    ..._diagnostics.keys,
    ..._badFish,
    ..._badDiagnostics,
  }.toList()..sort();
  Telemetry? get fish => enabled ? _fish[selectedDevice] : null;
  SensorDiagnostic? get diagnostic =>
      enabled ? _diagnostics[selectedDevice] : null;
  List<Telemetry> get fishRows =>
      enabled ? List.unmodifiable(_fish.values) : const [];
  bool get ready => fishReady && (!access.diagnostics || diagnosticsReady);
  bool get invalid =>
      _badFish.contains(selectedDevice) ||
      _badDiagnostics.contains(selectedDevice);

  SensorState get state {
    if (!enabled) return SensorState.unknown;
    if (error != null || !access.fish || invalid) return SensorState.error;
    if (databaseConnected != true || !ready) return SensorState.unknown;
    final f = fish, d = diagnostic;
    if (f != null &&
        !f.isStale(now) &&
        (d == null || f.timestamp.isAfter(d.timestamp))) {
      return SensorState.online;
    }
    if (d != null && !d.isStale(now)) return SensorState.diagnostic;
    if (f != null && !f.isStale(now)) return SensorState.online;
    if (f != null || d != null) return SensorState.stale;
    return SensorState.noData;
  }

  String get explanation {
    if (!enabled) {
      return 'Application monitoring paused. The ESP32 remains powered and may still publish.';
    }
    if (error != null) return error!;
    if (!access.fish) {
      return 'A verified human account with an authorized app role is required.';
    }
    if (invalid) {
      return 'Invalid sensor data received for this device. It cannot be used as a measurement.';
    }
    if (databaseConnected != true) {
      return 'Application database connection is unavailable or unknown. ESP32 connectivity is unknown.';
    }
    if (!ready) return 'Waiting for authorized database snapshots.';
    return switch (state) {
      SensorState.online =>
        'Recent fish telemetry received. Physical connection and calibration are not independently reported.',
      SensorState.diagnostic =>
        'Recent water or buffer test received. It is excluded from fish measurements and analytics.',
      SensorState.stale =>
        'Previous data is stale. STOP, idle, Wi-Fi loss and power loss cannot be distinguished without a device heartbeat.',
      SensorState.noData =>
        'No eligible data for the selected device. Firmware starts with publishing disabled. After both buffer checks pass, move to the actual specimen and use Serial START; STOP keeps publishing off.',
      _ => 'Device connectivity is unknown; no cloud heartbeat is implemented.',
    };
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void tick() {
    final retryAt = _retryAt;
    if (!_disposed &&
        enabled &&
        access.fish &&
        retryAt != null &&
        !_clock().toUtc().isBefore(retryAt)) {
      _restartFeeds();
    }
    _notify();
  }

  void _stop() {
    _epoch++;
    _retryAt = null;
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
    _fish = {};
    _diagnostics = {};
    _badFish = {};
    _badDiagnostics = {};
    fishReady = diagnosticsReady = false;
    databaseConnected = null;
    _offset = 0;
    testResult = null;
  }

  void _authorize(SensorAccess next) {
    if (next.uid == access.uid &&
        next.fish == access.fish &&
        next.diagnostics == access.diagnostics) {
      // A refreshed token can repair a denied listener without changing roles.
      if (enabled && access.fish && error != null) _restartFeeds();
      return;
    }
    _stop();
    access = next;
    _retryAttempt = 0;
    error = null;
    if (enabled && access.fish) _start();
    _notify();
  }

  void _listen<T>(Stream<T> stream, void Function(T) accept) {
    final epoch = _epoch;
    _subscriptions.add(
      stream.listen(
        (v) {
          if (_disposed || epoch != _epoch) return;
          try {
            accept(v);
            if (ready && databaseConnected == true) _retryAttempt = 0;
          } on Object catch (e) {
            _feedFailed(e);
          }
          _notify();
        },
        onError: (Object e) {
          if (_disposed || epoch != _epoch) return;
          _feedFailed(e);
          _notify();
        },
      ),
    );
  }

  void _feedFailed(Object failure) {
    _stop();
    error = _safeError(failure);
    if (!enabled || !access.fish || _disposed) return;
    final seconds = 2 << _retryAttempt.clamp(0, 4);
    if (_retryAttempt < 4) _retryAttempt++;
    _retryAt = _clock().toUtc().add(Duration(seconds: seconds));
  }

  void _restartFeeds() {
    _stop();
    error = null;
    if (enabled && access.fish) _start();
  }

  static String _safeError(Object e) {
    if (e is DiagnosticPermissionException ||
        e is FirebaseException && e.code == 'permission-denied') {
      return 'Database permission denied. Check verified email and account role, then refresh.';
    }
    if (e is FormatException) {
      return 'Invalid sensor data. Check device identity, fields and timestamps.';
    }
    if (e is TimeoutException) {
      return 'Database connection test timed out. Physical ESP32 connectivity is unknown.';
    }
    return 'Sensor feed could not be read. Check application authentication and network, then refresh.';
  }

  void _start() {
    _listen(source.watchOffset(), (int v) => _offset = v);
    _listen(source.watchConnected(), (bool v) => databaseConnected = v);
    _listen(source.watchFish(), (Object? v) {
      _acceptFish(v);
      fishReady = true;
    });
    if (access.diagnostics) {
      _listen(source.watchDiagnostics(), (Object? v) {
        _acceptDiagnostics(v);
        diagnosticsReady = true;
      });
    }
  }

  Map _collection(Object? value) {
    if (value == null) return const {};
    if (value is! Map) throw const FormatException('Invalid collection.');
    return value;
  }

  void _acceptFish(Object? value) {
    final rows = <String, Telemetry>{};
    final bad = <String>{};
    for (final e in _collection(value).entries) {
      final id = e.key.toString();
      try {
        final row = Telemetry.parse(id, e.value);
        if (!row.hasValidSensorValues ||
            row.deviceId != id ||
            row.timestamp.isAfter(now.add(const Duration(seconds: 5)))) {
          throw const FormatException('Invalid identity or time.');
        }
        rows[id] = row;
      } on FormatException {
        bad.add(id);
      }
    }
    _fish = rows;
    _badFish = bad;
    _selectDefault();
  }

  void _acceptDiagnostics(Object? value) {
    final rows = <String, SensorDiagnostic>{};
    final bad = <String>{};
    for (final e in _collection(value).entries) {
      final id = e.key.toString();
      try {
        rows[id] = SensorDiagnostic.parse(id, e.value, now);
      } on FormatException {
        bad.add(id);
      }
    }
    _diagnostics = rows;
    _badDiagnostics = bad;
    _selectDefault();
  }

  void _selectDefault() {
    if (selectedDevice == null && devices.length == 1) {
      selectedDevice = devices.single;
    }
  }

  void selectDevice(String id) {
    if (!devices.contains(id)) return;
    selectedDevice = id;
    testResult = null;
    _notify();
  }

  void setEnabled(bool value) {
    if (enabled == value) return;
    _stop();
    enabled = value;
    _retryAttempt = 0;
    error = null;
    if (enabled && access.fish) _start();
    _notify();
  }

  void refresh() {
    _retryAttempt = 0;
    _restartFeeds();
    _notify();
  }

  Future<void> testConnection() async {
    if (testing) return;
    if (!enabled) {
      testResult = 'Enable application monitoring before testing.';
      _notify();
      return;
    }
    testing = true;
    testResult = null;
    _notify();
    final epoch = _epoch, device = selectedDevice;
    try {
      final snapshot = await source
          .probe(diagnostics: access.diagnostics)
          .timeout(const Duration(seconds: 12));
      if (_disposed || epoch != _epoch || device != selectedDevice) return;
      _offset = snapshot.now.difference(_clock().toUtc()).inMilliseconds;
      _acceptFish(snapshot.fish);
      if (access.diagnostics) _acceptDiagnostics(snapshot.diagnostics);
      databaseConnected = true;
      fishReady = true;
      diagnosticsReady = access.diagnostics;
      error = null;
      String time(DateTime? t) => t?.toLocal().toString() ?? 'Unavailable';
      testResult =
          'Application authentication and authorized database read passed. '
          'Selected device: ${selectedDevice ?? 'none; select an available device'}. '
          '${state.label}: $explanation '
          'Fish timestamp: ${time(fish?.timestamp)}. Diagnostic timestamp: ${time(diagnostic?.timestamp)}. '
          '${access.diagnostics ? '' : 'Diagnostics require an inspector/admin role. '}'
          'Device heartbeat, Wi-Fi and device authentication: Unknown.';
    } on Object catch (e) {
      if (!_disposed && epoch == _epoch && device == selectedDevice) {
        error = _safeError(e);
        testResult = error;
      }
    } finally {
      testing = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _stop();
    unawaited(_auth?.cancel());
    super.dispose();
  }
}
