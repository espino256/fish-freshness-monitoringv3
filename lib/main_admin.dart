import 'package:flutter/material.dart';

import 'admin/admin_console.dart';
import 'core/app_theme.dart';
import 'services/firebase_service.dart';
import 'services/supabase_storage_service.dart';

/// Entry point for the separate super admin console:
///   flutter build web -t lib/main_admin.dart --base-href /aquasense-admin/
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseService.initialize();
  try {
    await SupabaseStorageService.initialize();
  } on Object {
    // Role calls report a clear error if Supabase is not configured.
  }
  runApp(AdminConsoleApp(theme: AppTheme.light));
}
