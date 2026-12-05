import 'package:aqua_sense/core/app_preferences.dart';
import 'package:aqua_sense/core/formatting.dart';
import 'package:aqua_sense/models/visual_inspection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('update notifies listeners and round-trips through JSON', () {
    final prefs = AppPreferences(persist: false);
    var calls = 0;
    prefs.addListener(() => calls++);
    prefs.update(() {
      prefs.themeMode = ThemeMode.dark;
      prefs.defaultPart = FishPart.eyes;
      prefs.minConfidence = 0.8;
      prefs.dateFormat = DateFormatStyle.iso;
      prefs.classMap = [
        VisualFreshness.spoiled,
        VisualFreshness.moderate,
        VisualFreshness.fresh,
      ];
    });
    expect(calls, 1);
    final copy = AppPreferences(persist: false);
    copy.toJson(); // must not throw
    expect(prefs.toJson()['themeMode'], 'dark');
    expect(prefs.toJson()['classMap'], ['spoiled', 'moderate', 'fresh']);
    prefs.dispose();
    copy.dispose();
  });

  test('brightness follows theme mode, then the platform', () {
    final prefs = AppPreferences(persist: false);
    expect(prefs.resolveBrightness(Brightness.dark), Brightness.dark);
    prefs.themeMode = ThemeMode.light;
    expect(prefs.resolveBrightness(Brightness.dark), Brightness.light);
    prefs.themeMode = ThemeMode.dark;
    expect(prefs.resolveBrightness(Brightness.light), Brightness.dark);
    prefs.dispose();
  });

  test('date formatting honours the chosen style', () {
    final t = DateTime(2026, 11, 23, 21, 45);
    expect(formatDateTime(t, DateFormatStyle.usLong), 'Nov 23, 2026 9:45 PM');
    expect(formatDateTime(t, DateFormatStyle.dayFirst), '23/11/2026 21:45');
    expect(formatDateTime(t, DateFormatStyle.iso), '2026-11-23 21:45');
  });

  test('ESP32-CAM mode persists and reversed legacy endpoints migrate', () async {
    SharedPreferences.setMockInitialValues({
      'aqua_sense.preferences.v2':
          '{"camMode":"standard","camStreamUrl":"http://192.168.1.11","camControlUrl":"http://192.168.1.11:81","camCaptureUrl":"http://192.168.1.11/capture"}',
    });
    final prefs = AppPreferences();
    await prefs.load();
    expect(prefs.camMode, Esp32CamMode.standard);
    expect(prefs.camStreamUrl, 'http://192.168.1.11:81');
    expect(prefs.camControlUrl, 'http://192.168.1.11');
    expect(prefs.camCaptureUrl, 'http://192.168.1.11/capture');

    prefs.update(() => prefs.camMode = Esp32CamMode.secured);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final restored = AppPreferences();
    await restored.load();
    expect(restored.camMode, Esp32CamMode.secured);
    prefs.dispose();
    restored.dispose();
  });
}
