import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'role_admin_service.dart';

abstract final class HumanInspectionAccess {
  static const roles = {'consumer', 'vendor', 'inspector', 'admin'};
  static bool isVerifiedHuman(bool verified, Map<String, dynamic> claims) =>
      verified &&
      claims['email_verified'] == true &&
      roles.contains(claims['app_role'] ?? claims['role']) &&
      !{'ph_device', 'camera_device'}.contains(claims['role']) &&
      !{'ph_device', 'camera_device'}.contains(claims['app_role']);

  static bool permits(bool verified, Map<String, dynamic> claims) =>
      isVerifiedHuman(verified, claims) &&
      claims['role'] == 'authenticated' &&
      roles.contains(claims['app_role']);

  /// Server reload rejects disabled/deleted accounts. The Edge Function repairs
  /// trusted claims, including accounts with app_role but no Supabase role.
  static Future<void> require(String uid) async {
    final auth = FirebaseAuth.instance;
    var user = auth.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('Sign in to the owning account.');
    }
    await user.reload().timeout(const Duration(seconds: 15));
    user = auth.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('The account changed. Sign in again.');
    }
    var token = await user.getIdTokenResult(true);
    var claims = token.claims ?? <String, dynamic>{};
    if (claims['role'] != 'authenticated' || claims['app_role'] == null) {
      await RoleAdminService().ensureDefaultRole();
      token = await user.getIdTokenResult(true);
      claims = token.claims ?? <String, dynamic>{};
    }
    final project = Firebase.app().options.projectId;
    if (claims['iss'] != 'https://securetoken.google.com/$project' ||
        claims['aud'] != project ||
        claims['sub'] != uid) {
      throw StateError(
        'Firebase identity does not match this project and account.',
      );
    }
    if (!permits(user.emailVerified, claims)) {
      throw StateError(
        'Verify your email and refresh account setup before saving. Human accounts only.',
      );
    }
    if (auth.currentUser?.uid != uid) {
      throw StateError('The account changed. Retry after signing in.');
    }
  }
}
