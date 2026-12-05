import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

class DiagnosticAccess {
  const DiagnosticAccess(this.uid, this.allowed);
  final String? uid;
  final bool allowed;

  static bool permits(bool verified, Map<String, dynamic> claims) {
    const devices = {'ph_device', 'camera_device'};
    final app = claims['app_role'], legacy = claims['role'];
    final role = app ?? legacy;
    return verified &&
        !devices.contains(app) &&
        !devices.contains(legacy) &&
        (role == 'inspector' || role == 'admin');
  }
}

/// Read-only boundary: no fish, Firestore, Supabase or write operations.
abstract class SensorDiagnosticsSource {
  Stream<DiagnosticAccess> watchAccess();
  Stream<bool> watchConnected();
  Stream<int> watchServerOffset();
  Stream<List<String>> watchDevices();
  Stream<Object?> watchDevice(String uid);
}

class DiagnosticPermissionException implements Exception {
  const DiagnosticPermissionException();
}

class FirebaseSensorDiagnosticsSource implements SensorDiagnosticsSource {
  FirebaseSensorDiagnosticsSource({
    FirebaseAuth? auth,
    FirebaseDatabase? database,
  }) : _auth = auth ?? FirebaseAuth.instance,
       _db = database ?? FirebaseDatabase.instance;
  final FirebaseAuth _auth;
  final FirebaseDatabase _db;

  Stream<T> _guard<T>(Stream<T> stream) => stream.transform(
    StreamTransformer<T, T>.fromHandlers(
      handleError: (error, stack, sink) => sink.addError(
        error is FirebaseException && error.code == 'permission-denied'
            ? const DiagnosticPermissionException()
            : error,
        stack,
      ),
    ),
  );

  @override
  Stream<DiagnosticAccess> watchAccess() =>
      _auth.idTokenChanges().asyncMap((user) async {
        if (user == null) return const DiagnosticAccess(null, false);
        final token = await user.getIdTokenResult();
        if (_auth.currentUser?.uid != user.uid) {
          return const DiagnosticAccess(null, false);
        }
        final claims = token.claims ?? <String, dynamic>{};
        return DiagnosticAccess(
          user.uid,
          DiagnosticAccess.permits(
            user.emailVerified && claims['email_verified'] == true,
            claims,
          ),
        );
      });

  @override
  Stream<bool> watchConnected() => _db
      .ref('.info/connected')
      .onValue
      .map((event) => event.snapshot.value == true);

  @override
  Stream<int> watchServerOffset() => _db
      .ref('.info/serverTimeOffset')
      .onValue
      .map((event) => (event.snapshot.value as num?)?.toInt() ?? 0);

  @override
  Stream<List<String>> watchDevices() => _guard(
    _db.ref('sensor_tests').onValue.map((event) {
      final value = event.snapshot.value;
      if (value == null) return <String>[];
      if (value is! Map) {
        throw const FormatException('Invalid diagnostic collection.');
      }
      return value.keys.map((key) => key.toString()).toList()..sort();
    }),
  );

  @override
  Stream<Object?> watchDevice(String uid) => _guard(
    _db.ref('sensor_tests/$uid').onValue.map((event) => event.snapshot.value),
  );
}
