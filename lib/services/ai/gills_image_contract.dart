class GillsPreprocessingUnavailable implements Exception {
  const GillsPreprocessingUnavailable();
  @override
  String toString() =>
      'Verified Gills image preprocessing is unavailable. Reinstall a build containing the native image library.';
}
