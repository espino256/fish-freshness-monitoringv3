import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'core/app_preferences.dart';
import 'core/app_info.dart';
import 'core/app_theme.dart';
import 'screens/app_shell.dart';
import 'screens/login_screen.dart';
import 'services/auth_session_controller.dart';
import 'services/firebase_service.dart';
import 'services/supabase_storage_service.dart';
import 'widgets/aqua_splash.dart';
import 'widgets/auth_navigation.dart';
import 'widgets/soft_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final name in ['LICENSE.md', 'README.ijg', 'README.md']) {
      yield LicenseEntryWithLineBreaks([
        'libjpeg-turbo 2.1.4',
      ], await rootBundle.loadString('assets/licenses/libjpeg-turbo-$name'));
    }
  });
  await FirebaseService.initialize();
  // Supabase is optional at startup: Firebase login, IoT and history remain available.
  try {
    await SupabaseStorageService.initialize();
  } on Object {
    // Storage failures are shown when a user attempts to save an image.
  }
  runApp(const AquaSenseApp());
}

class AquaSenseApp extends StatefulWidget {
  const AquaSenseApp({super.key, this.initializeFirebase});
  final Future<void> Function()? initializeFirebase;
  @override
  State<AquaSenseApp> createState() => _AquaSenseAppState();
}

class _AquaSenseAppState extends State<AquaSenseApp> {
  final _preferences = AppPreferences();
  final _navigator = GlobalKey<NavigatorState>();
  AuthSessionController? _session;
  String? _observedSessionUid;
  bool _initializing = true;
  String? _startupError;
  @override
  void initState() {
    super.initState();
    _preferences.load();
    _initializeFirebase();
  }

  Future<void> _initializeFirebase() async {
    final splashDelay = Future<void>.delayed(
      const Duration(milliseconds: 2500),
    );
    String? errorMessage;
    try {
      await (widget.initializeFirebase?.call() ?? FirebaseService.initialize())
          .timeout(const Duration(milliseconds: 2500));
    } catch (error) {
      errorMessage = authMessage(error);
    }
    await splashDelay;
    if (!mounted) return;
    setState(() {
      _initializing = false;
      _startupError = errorMessage;
    });
    if (FirebaseService.isReady) _attachSession();
  }

  void _attachSession() {
    if (_session != null) return;
    _session = AuthSessionController(FirebaseAuth.instance);
    _observedSessionUid = _session!.user?.uid;
    _session!.addListener(_sessionChanged);
    _session!.start();
    if (mounted) setState(() {});
  }

  void _sessionChanged() {
    if (!mounted) return;
    final currentUid = _session?.user?.uid;
    if (currentUid != _observedSessionUid) {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      _observedSessionUid = currentUid;
    }
    setState(() {});
    if (_session?.user == null) {
      _navigator.currentState?.popUntil((route) => route.isFirst);
    }
  }

  void _authenticated(String uid) {
    if (!mounted) return;
    _attachSession();
    // accept() reads the SDK's currentUser immediately; no stream wait,
    // verification route, profile write or extra sign-in is on this path.
    AuthSessionNavigation(
      session: _session!,
      navigator: _navigator.currentState!,
    ).complete(uid);
    setState(() {
      _initializing = false;
      _startupError = null;
    });
  }

  void _retryFirebase() {
    // A signed-in user can refresh without returning to the splash/login page.
    if (_session?.user != null) {
      _session!.accept(_session!.user!.uid);
      return;
    }
    setState(() {
      _initializing = true;
      _startupError = null;
    });
    _initializeFirebase();
  }

  @override
  void dispose() {
    _session?.removeListener(_sessionChanged);
    _session?.dispose();
    _preferences.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PreferencesScope(
    preferences: _preferences,
    child: AnimatedBuilder(
      animation: _preferences,
      builder: (context, _) => MaterialApp(
        navigatorKey: _navigator,
        title: AppInfo.name,
        debugShowCheckedModeBanner: false,
        theme: _preferences.highContrast
            ? AppTheme.highContrast
            : AppTheme.light,
        builder: (context, child) =>
            OceanBackdrop(child: child ?? const SizedBox()),
        home: _home(),
      ),
    ),
  );
  Widget _home() {
    if (_initializing) return const AquaSplash();
    final user = _session?.user;
    if (user != null) {
      return AppShell(
        key: ValueKey(user.uid),
        userUid: user.uid,
        onRetryCloud: _retryFirebase,
      );
    }
    return LoginScreen(
      startupError:
          _startupError ??
          (!FirebaseService.isReady
              ? 'Firebase authentication requires configuration. Add your local build configuration to sign in.'
              : null),
      authError: _session?.error,
      onRetry: _retryFirebase,
      onAuthenticated: _authenticated,
    );
  }
}
