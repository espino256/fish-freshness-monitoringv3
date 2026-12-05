import 'package:aqua_sense/core/app_theme.dart';
import 'package:aqua_sense/screens/sensor_diagnostics_screen.dart';
import 'package:aqua_sense/services/sensor_diagnostics_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'sensor_diagnostics_test.dart' show DiagnosticFake, diagnosticPayload;

void main() {
  testWidgets(
    'diagnostics route hides readings until independently authorized',
    (tester) async {
      final source = DiagnosticFake();
      final c = SensorDiagnosticsController(source, autoTick: false);
      await tester.pumpWidget(
        MaterialApp(home: SensorDiagnosticsScreen(controller: c)),
      );
      expect(find.textContaining('requires a verified'), findsOneWidget);
      expect(find.byKey(const ValueKey('diagnostic-ph')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await source.close();
    },
  );
  testWidgets(
    'responsive diagnostics show real values, neutral scale and stale state',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final width in [320.0, 390.0, 768.0, 1280.0, 1920.0]) {
        tester.view.physicalSize = Size(width, 1000);
        final source = DiagnosticFake();
        var now = DateTime.utc(2026, 11, 29);
        final c = SensorDiagnosticsController(
          source,
          clock: () => now,
          autoTick: false,
        );
        source.authorize();
        source.record('sensor1').add(diagnosticPayload(now));
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: SensorDiagnosticsScreen(controller: c),
          ),
        );
        await tester.pump();
        expect(find.text('SENSOR TEST — NOT FISH MEASUREMENT'), findsOneWidget);
        expect(find.text('6.200'), findsOneWidget);
        expect(find.text('1650.00 mV'), findsOneWidget);
        expect(find.text('Fresh'), findsNothing);
        expect(find.text('Spoiled'), findsNothing);
        expect(tester.takeException(), isNull, reason: 'width $width');
        now = now.add(const Duration(seconds: 30));
        c.tick();
        await tester.pump();
        expect(find.text('6.200'), findsNothing);
        expect(find.textContaining('Stale —'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        c.dispose();
        await source.close();
      }
    },
  );
}
