import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/sensor_diagnostic.dart';
import 'sensor_diagnostics_repository.dart';

enum DiagnosticState {
  denied,
  connecting,
  offline,
  empty,
  waiting,
  invalid,
  stale,
  live,
  permissionDenied,
  error,
}

class SensorDiagnosticsController extends ChangeNotifier {
  SensorDiagnosticsController(
    this.source, {
    DateTime Function()? clock,
    bool autoTick = true,
  }) : _clock = clock ?? DateTime.now {
    _access = source.watchAccess().listen(
      _authorize,
      onError: (Object _) => _authorize(const DiagnosticAccess(null, false)),
    );
    if (autoTick) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    }
  }
  final SensorDiagnosticsSource source;
  final DateTime Function() _clock;
  StreamSubscription<DiagnosticAccess>? _access;
  StreamSubscription<bool>? _connection;
  StreamSubscription<int>? _offset;
  StreamSubscription<List<String>>? _devices;
  StreamSubscription<Object?>? _reading;
  Timer? _timer;
  bool _disposed = false, _connected = false;
  int _epoch = 0, _selection = 0, _offsetMs = 0;
  DiagnosticAccess _authority = const DiagnosticAccess(null, false);
  DiagnosticState _feed = DiagnosticState.empty;
  List<String> devices = const [];
  String? selectedDevice;
  String selectedMedium = 'WATER';
  SensorDiagnostic? latest;
  final List<SensorDiagnostic> _chart = [];
  List<SensorDiagnostic> get chart => List.unmodifiable(_chart);
  bool get authorized => _authority.allowed;
  DateTime get now => _clock().toUtc().add(Duration(milliseconds: _offsetMs));
  DiagnosticState get state {
    if (!authorized) return DiagnosticState.denied;
    if (_feed == DiagnosticState.permissionDenied ||
        _feed == DiagnosticState.error) {
      return _feed;
    }
    if (!_connected) return DiagnosticState.offline;
    if (_feed != DiagnosticState.live) return _feed;
    return latest!.isStale(now) ? DiagnosticState.stale : DiagnosticState.live;
  }

  SensorDiagnostic? get current =>
      state == DiagnosticState.live ? latest : null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void tick() => _notify();
  void _cancelData() {
    _epoch++;
    _selection++;
    unawaited(_connection?.cancel());
    unawaited(_offset?.cancel());
    unawaited(_devices?.cancel());
    unawaited(_reading?.cancel());
    _connection = null;
    _offset = null;
    _devices = null;
    _reading = null;
    _connected = false;
    _offsetMs = 0;
    devices = const [];
    selectedDevice = null;
    latest = null;
    _chart.clear();
  }

  void _authorize(DiagnosticAccess access) {
    if (_disposed) return;
    if (access.uid == _authority.uid && access.allowed == _authority.allowed) {
      return;
    }
    _cancelData();
    _authority = access;
    _feed = DiagnosticState.connecting;
    if (access.allowed) {
      final epoch = _epoch;
      _offset = source.watchServerOffset().listen((offset) {
        if (_disposed || epoch != _epoch) return;
        _offsetMs = offset;
        _notify();
      }, onError: (Object e) => _fail(e, epoch));
      _connection = source.watchConnected().listen((connected) {
        if (_disposed || epoch != _epoch) return;
        _connected = connected;
        _notify();
      }, onError: (Object e) => _fail(e, epoch));
      _devices = source.watchDevices().listen((ids) {
        if (_disposed || epoch != _epoch) return;
        devices = List.unmodifiable(ids);
        if (!ids.contains(selectedDevice)) {
          selectDevice(ids.isEmpty ? null : ids.first);
        }
        _notify();
      }, onError: (Object e) => _fail(e, epoch));
    }
    _notify();
  }

  void _fail(Object error, int epoch) {
    if (_disposed || epoch != _epoch) return;
    // Never display raw backend errors or credentials.
    final code = error is DiagnosticPermissionException
        ? 'permission-denied'
        : (error is FormatException ? 'invalid' : 'error');
    if (code == 'permission-denied' || code == 'error') _cancelData();
    _feed = code == 'permission-denied'
        ? DiagnosticState.permissionDenied
        : code == 'invalid'
        ? DiagnosticState.invalid
        : DiagnosticState.error;
    latest = null;
    _chart.clear();
    _notify();
  }

  void selectDevice(String? uid) {
    if (_disposed || !authorized || (uid != null && !devices.contains(uid))) {
      return;
    }
    final selection = ++_selection;
    final epoch = _epoch;
    unawaited(_reading?.cancel());
    _reading = null;
    selectedDevice = uid;
    latest = null;
    _chart.clear();
    _feed = uid == null ? DiagnosticState.empty : DiagnosticState.waiting;
    if (uid != null) {
      _reading = source
          .watchDevice(uid)
          .listen(
            (value) {
              if (_disposed || epoch != _epoch || selection != _selection) {
                return;
              }
              _accept(uid, value);
            },
            onError: (Object e) {
              if (selection == _selection) _fail(e, epoch);
            },
            onDone: () {
              if (!_disposed && epoch == _epoch && selection == _selection) {
                _feed = DiagnosticState.error;
                latest = null;
                _notify();
              }
            },
          );
    }
    _notify();
  }

  void selectMedium(String medium) {
    if (!SensorDiagnostic.media.contains(medium) || selectedMedium == medium) {
      return;
    }
    selectedMedium = medium;
    _chart.clear();
    if (latest?.medium != medium) {
      latest = null;
      _feed = DiagnosticState.waiting;
    }
    // Re-read the selected snapshot for this local display filter.
    if (selectedDevice != null) selectDevice(selectedDevice);
    _notify();
  }

  void _accept(String uid, Object? value) {
    if (value == null) {
      latest = null;
      _feed = DiagnosticState.empty;
      _notify();
      return;
    }
    try {
      final snapshot = SensorDiagnostic.parse(uid, value, now);
      if (snapshot.medium != selectedMedium) {
        latest = null;
        _feed = DiagnosticState.waiting;
        _notify();
        return;
      }
      // No replay or duplicate can refresh liveness or consume chart memory.
      if (_chart.isNotEmpty &&
          !snapshot.timestamp.isAfter(_chart.last.timestamp)) {
        return;
      }
      latest = snapshot;
      _feed = DiagnosticState.live;
      if (!snapshot.isStale(now)) {
        _chart.add(snapshot);
        if (_chart.length > 120) _chart.removeAt(0);
      }
    } on FormatException {
      latest = null;
      _feed = DiagnosticState.invalid;
    }
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _cancelData();
    unawaited(_access?.cancel());
    super.dispose();
  }
}
