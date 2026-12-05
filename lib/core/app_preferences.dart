import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/visual_inspection.dart';
import 'formatting.dart';

enum Esp32CamMode { secured, standard }

/// User-adjustable settings. Every change notifies listeners immediately and is
/// saved to the device in the background ("Changes are saved automatically").
class AppPreferences extends ChangeNotifier {
  AppPreferences({this.persist = true});

  /// Disabled by tests that must not touch platform storage.
  final bool persist;

  static const _storageKey = 'aqua_sense.preferences.v2';

  /// Output order of the three-class freshness models (index → label).
  /// Recorded as a setting because the exported models carry no label file.
  static const defaultClassMap = [
    VisualFreshness.fresh,
    VisualFreshness.moderate,
    VisualFreshness.spoiled,
  ];

  bool highContrast = false;
  ThemeMode themeMode = ThemeMode.system;
  DateFormatStyle dateFormat = DateFormatStyle.usLong;
  FishPart defaultPart = FishPart.gills;
  bool autoSave = true;
  bool showPhInInspection = true;
  bool liveSensor = true;
  bool alertsEnabled = true;
  bool alertSpoiled = true;
  bool alertOffline = true;
  bool useEspCamByDefault = false;
  bool useFineTunedScales = false;
  double minConfidence = 0.6;
  int historyRowsPerPage = 10;
  String camStreamUrl = 'http://192.168.1.11:81';
  String camControlUrl = 'http://192.168.1.11';
  String camCaptureUrl = 'http://192.168.1.11/capture';
  Esp32CamMode camMode = Esp32CamMode.secured;
  List<VisualFreshness> classMap = List.of(defaultClassMap);

  /// Compatibility helper used by older call sites.
  void setContrast(bool value) => update(() => highContrast = value);

  /// Applies [change], notifies listeners and saves the result.
  void update(VoidCallback change) {
    change();
    notifyListeners();
    unawaited(_save());
  }

  Brightness resolveBrightness(Brightness platform) => switch (themeMode) {
    ThemeMode.light => Brightness.light,
    ThemeMode.dark => Brightness.dark,
    ThemeMode.system => platform,
  };

  Map<String, Object?> toJson() => {
    'highContrast': highContrast,
    'themeMode': themeMode.name,
    'dateFormat': dateFormat.name,
    'defaultPart': defaultPart.name,
    'autoSave': autoSave,
    'showPhInInspection': showPhInInspection,
    'liveSensor': liveSensor,
    'alertsEnabled': alertsEnabled,
    'alertSpoiled': alertSpoiled,
    'alertOffline': alertOffline,
    'useEspCamByDefault': useEspCamByDefault,
    'useFineTunedScales': useFineTunedScales,
    'minConfidence': minConfidence,
    'historyRowsPerPage': historyRowsPerPage,
    'camStreamUrl': camStreamUrl,
    'camControlUrl': camControlUrl,
    'camCaptureUrl': camCaptureUrl,
    'camMode': camMode.name,
    'classMap': [for (final c in classMap) c.name],
  };

  void _apply(Map<String, dynamic> json) {
    bool flag(String key, bool fallback) =>
        json[key] is bool ? json[key] as bool : fallback;
    highContrast = flag('highContrast', highContrast);
    themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == json['themeMode'],
      orElse: () => ThemeMode.system,
    );
    dateFormat = DateFormatStyle.byName(json['dateFormat'] as String?);
    defaultPart = FishPart.values.firstWhere(
      (p) => p.name == json['defaultPart'],
      orElse: () => FishPart.gills,
    );
    autoSave = flag('autoSave', autoSave);
    showPhInInspection = flag('showPhInInspection', showPhInInspection);
    liveSensor = flag('liveSensor', liveSensor);
    alertsEnabled = flag('alertsEnabled', alertsEnabled);
    alertSpoiled = flag('alertSpoiled', alertSpoiled);
    alertOffline = flag('alertOffline', alertOffline);
    useEspCamByDefault = flag('useEspCamByDefault', useEspCamByDefault);
    useFineTunedScales = flag('useFineTunedScales', useFineTunedScales);
    final confidence = json['minConfidence'];
    if (confidence is num && confidence >= 0.3 && confidence <= 0.95) {
      minConfidence = confidence.toDouble();
    }
    final rows = json['historyRowsPerPage'];
    if (rows is int && const [10, 25, 50].contains(rows)) {
      historyRowsPerPage = rows;
    }
    final stream = json['camStreamUrl'];
    if (stream is String && stream.trim().isNotEmpty) camStreamUrl = stream;
    final control = json['camControlUrl'];
    if (control is String && control.trim().isNotEmpty) camControlUrl = control;
    final capture = json['camCaptureUrl'];
    if (capture is String && capture.trim().isNotEmpty) camCaptureUrl = capture;
    // Correct the earlier reversed Arduino defaults without overriding custom URLs.
    if (camStreamUrl == 'http://192.168.1.11' &&
        camControlUrl == 'http://192.168.1.11:81' &&
        camCaptureUrl == 'http://192.168.1.11/capture') {
      camStreamUrl = 'http://192.168.1.11:81';
      camControlUrl = 'http://192.168.1.11';
    }
    camMode = Esp32CamMode.values.firstWhere(
      (mode) => mode.name == json['camMode'],
      orElse: () => Esp32CamMode.secured,
    );
    final map = json['classMap'];
    if (map is List && map.length == 3) {
      final parsed = [
        for (final name in map)
          VisualFreshness.values.firstWhere(
            (f) => f.name == name,
            orElse: () => VisualFreshness.inconclusive,
          ),
      ];
      final valid =
          !parsed.contains(VisualFreshness.inconclusive) &&
          parsed.toSet().length == 3;
      if (valid) classMap = parsed;
    }
  }

  /// Restores saved settings. Failures keep the defaults.
  Future<void> load() async {
    if (!persist) return;
    try {
      final store = await SharedPreferences.getInstance();
      final source = store.getString(_storageKey);
      if (source == null || source.isEmpty) return;
      final decoded = jsonDecode(source);
      if (decoded is Map) {
        _apply(Map<String, dynamic>.from(decoded));
        notifyListeners();
      }
    } on Object {
      // Storage unavailable: continue with defaults.
    }
  }

  Future<void> _save() async {
    if (!persist) return;
    try {
      final store = await SharedPreferences.getInstance();
      await store.setString(_storageKey, jsonEncode(toJson()));
    } on Object {
      // Preferences remain active for this session even if saving fails.
    }
  }
}

class PreferencesScope extends InheritedNotifier<AppPreferences> {
  const PreferencesScope({
    super.key,
    required AppPreferences preferences,
    required super.child,
  }) : super(notifier: preferences);
  static AppPreferences? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PreferencesScope>()?.notifier;
}
