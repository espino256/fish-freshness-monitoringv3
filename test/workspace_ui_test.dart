import 'package:aqua_sense/core/app_preferences.dart';
import 'package:aqua_sense/core/app_info.dart';
import 'package:aqua_sense/core/app_theme.dart';
import 'package:aqua_sense/screens/app_shell.dart';
import 'package:aqua_sense/screens/camera_screen.dart';
import 'package:aqua_sense/screens/dashboard_screen.dart';
import 'package:aqua_sense/screens/history_screen.dart';
import 'package:aqua_sense/screens/settings_screen.dart';
import 'package:aqua_sense/services/demo_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'every workspace page renders on phone, tablet and desktop, in both themes',
    (tester) async {
      await (FontLoader('AquaSans')
            ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
            ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf')))
          .load();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final session = DemoSession()..enable();
      final prefs = AppPreferences(persist: false);
      addTearDown(session.dispose);
      addTearDown(prefs.dispose);

      for (final width in [320.0, 360.0, 390.0, 768.0, 1280.0, 1920.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpWidget(
          DemoScope(
            session: session,
            child: PreferencesScope(
              preferences: prefs,
              child: MaterialApp(theme: AppTheme.light, home: const AppShell()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DashboardScreen), findsOneWidget);
        expect(find.text(AppInfo.name), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'dashboard at $width');

        // Theme toggle works.
        final toDark = find.byTooltip('Switch to dark mode');
        expect(toDark, findsOneWidget);
        await tester.tap(toDark);
        await tester.pumpAndSettle();
        expect(prefs.themeMode, ThemeMode.dark);
        expect(find.byTooltip('Switch to light mode'), findsOneWidget);
        expect(
          tester.takeException(),
          isNull,
          reason: 'dark dashboard at $width',
        );

        final pages = <String, Type>{
          width < 600 ? 'Inspect' : 'Camera & AI Inspection': CameraScreen,
          'History': HistoryScreen,
          'Settings': SettingsScreen,
        };
        for (final entry in pages.entries) {
          await tester.tap(find.text(entry.key).first);
          await tester.pumpAndSettle();
          expect(find.byType(entry.value), findsOneWidget);
          if (entry.value == SettingsScreen) {
            expect(find.text(AppInfo.name), findsAtLeastNWidgets(1));
          }
          expect(
            tester.takeException(),
            isNull,
            reason: '${entry.key} at $width',
          );
        }
        await tester.tap(find.byTooltip('Switch to light mode'));
        await tester.pumpAndSettle();
        expect(prefs.themeMode, ThemeMode.light);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
