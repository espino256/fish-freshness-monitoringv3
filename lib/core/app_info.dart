/// Static application metadata shown in Settings → System / General.
abstract final class AppInfo {
  static const name = 'Fish-Freshness Monitoring';
  static String get splashName =>
      name.replaceFirst(' Monitoring', '\nMonitoring');
  static const tagline = 'Smart Fish Freshness Monitoring System';
  static const version = '1.1.0';
  static const build = '2';
  static const sensorDeviceLabel = 'ESP32 DevKit V1';
  static const sensorChannelLabel = 'GPIO34 · 12-bit ADC';
}
