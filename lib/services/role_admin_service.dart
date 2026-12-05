import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../core/config/supabase_config.dart';

/// Roles the super admin can assign from the app. `super_admin` is stored as
/// app_role admin plus the super_admin flag (see supabase/functions/admin-roles/roles.js).
const assignableRoles = <String, String>{
  'inspector': 'Student (inspector)',
  'admin': 'Faculty (admin)',
  'super_admin': 'Super admin',
  'consumer': 'Viewer (consumer)',
  'vendor': 'Vendor',
};

String roleLabel(String role) => switch (role) {
  'none' => 'No role',
  'ph_device' => 'pH sensor device',
  'camera_device' => 'Camera device',
  _ => assignableRoles[role] ?? role,
};

class AppUser {
  const AppUser({
    required this.uid,
    required this.role,
    required this.emailVerified,
    this.email,
    this.displayName,
    this.disabled = false,
    this.lastSignInAt,
  });

  final String uid;
  final String? email;
  final String? displayName;
  final bool emailVerified;
  final bool disabled;
  final String role;
  final DateTime? lastSignInAt;

  bool get isDevice => role == 'ph_device' || role == 'camera_device';

  static AppUser? fromJson(Object? v) {
    if (v is! Map || v['uid'] is! String) return null;
    final last = v['lastSignInAt'];
    return AppUser(
      uid: v['uid'] as String,
      email: v['email'] is String ? v['email'] as String : null,
      displayName: v['displayName'] is String
          ? v['displayName'] as String
          : null,
      emailVerified: v['emailVerified'] == true,
      disabled: v['disabled'] == true,
      role: v['role'] is String ? v['role'] as String : 'none',
      lastSignInAt: last is num
          ? DateTime.fromMillisecondsSinceEpoch(last.toInt(), isUtc: true)
          : null,
    );
  }
}

class RoleAdminException implements Exception {
  RoleAdminException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Calls the `admin-roles` Supabase Edge Function (free tier) with the
/// signed-in user's Firebase ID token. The function verifies the token and
/// sets Firebase custom claims, so Firebase can stay on the free Spark plan.
/// See supabase/functions/admin-roles/index.ts.
class RoleAdminService {
  RoleAdminService({http.Client? client}) : _client = client;

  final http.Client? _client;

  Future<Object?> _call(String action, Map<String, Object?> data) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw RoleAdminException('Sign in first.');
    if (!SupabaseConfig.isValid) {
      throw RoleAdminException(
        'Role management needs the Supabase URL and key in this app build.',
      );
    }
    final token = await user.getIdToken();
    final client = _client ?? http.Client();
    final http.Response res;
    try {
      res = await client
          .post(
            Uri.parse('${SupabaseConfig.url}/functions/v1/admin-roles'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
              'apikey': SupabaseConfig.publishableKey,
            },
            body: jsonEncode({'action': action, ...data}),
          )
          .timeout(const Duration(seconds: 20));
    } on Object {
      throw RoleAdminException(
        'Could not reach the server. Check your connection.',
      );
    } finally {
      if (_client == null) client.close();
    }
    final Object? body;
    try {
      body = jsonDecode(res.body);
    } on FormatException {
      throw RoleAdminException(
        res.statusCode == 404
            ? 'Role management is not deployed yet.'
            : 'Unexpected server response (${res.statusCode}).',
      );
    }
    if (body is Map && body['error'] is Map) {
      final err = body['error'] as Map;
      throw RoleAdminException('${err['message'] ?? 'Request refused.'}');
    }
    if (body is Map && res.statusCode == 200) return body['result'];
    throw RoleAdminException('Unexpected server response (${res.statusCode}).');
  }

  /// Gives an account with no role the starting role (viewer). Safe to call
  /// on every app start; it never changes an existing role.
  Future<bool> ensureDefaultRole() async {
    final user = FirebaseAuth.instance.currentUser;
    final result = await _call('ensureDefaultRole', const {});
    if (user != null && FirebaseAuth.instance.currentUser?.uid == user.uid) {
      await user.getIdToken(true);
    }
    return result is Map && result['changed'] == true;
  }

  Future<List<AppUser>> listUsers() async {
    final result = await _call('listUsers', const {});
    final users = result is Map ? result['users'] : null;
    final out = <AppUser>[
      if (users is List)
        for (final u in users) ?AppUser.fromJson(u),
    ];
    out.sort(
      (a, b) => (a.email ?? a.uid).toLowerCase().compareTo(
        (b.email ?? b.uid).toLowerCase(),
      ),
    );
    return out;
  }

  Future<void> setRole(String uid, String role) =>
      _call('setRole', {'uid': uid, 'role': role});

  Future<void> markEmailVerified(String uid) =>
      _call('verifyEmail', {'uid': uid});
}
