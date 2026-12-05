import 'package:flutter/material.dart';

/// Semantic colours for the signed-in workspace, with light and dark variants.
///
/// Screens read the active palette through `context.pal`, so a single theme
/// switch re-colours every card, chart and chip consistently.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.dark,
    required this.page,
    required this.card,
    required this.cardAlt,
    required this.border,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.accentDeep,
    required this.accentSoft,
    required this.onAccent,
    required this.fresh,
    required this.moderate,
    required this.spoiled,
    required this.inconclusive,
    required this.shadow,
  });

  final bool dark;
  final Color page,
      card,
      cardAlt,
      border,
      ink,
      muted,
      accent,
      accentDeep,
      accentSoft,
      onAccent,
      fresh,
      moderate,
      spoiled,
      inconclusive,
      shadow;

  static const light = AppPalette(
    dark: false,
    page: Color(0xFFEAF3F5),
    card: Color(0xFFFFFFFF),
    cardAlt: Color(0xFFF1F7F8),
    border: Color(0xFFD3E4E7),
    ink: Color(0xFF0F2C39),
    muted: Color(0xFF526D78),
    accent: Color(0xFF0E7C86),
    accentDeep: Color(0xFF0A5F69),
    accentSoft: Color(0xFFD8EFEE),
    onAccent: Color(0xFFFFFFFF),
    fresh: Color(0xFF1B9A55),
    moderate: Color(0xFFC27A00),
    spoiled: Color(0xFFD64545),
    inconclusive: Color(0xFF6B7F88),
    shadow: Color(0xFF0A2A36),
  );

  static const darkMode = AppPalette(
    dark: true,
    page: Color(0xFF0D222C),
    card: Color(0xFF14303D),
    cardAlt: Color(0xFF1A3B4A),
    border: Color(0xFF28505F),
    ink: Color(0xFFE8F3F5),
    muted: Color(0xFF9DB9C2),
    accent: Color(0xFF3DB8B0),
    accentDeep: Color(0xFF2B9A94),
    accentSoft: Color(0xFF1D4A52),
    onAccent: Color(0xFF04222A),
    fresh: Color(0xFF3DD68C),
    moderate: Color(0xFFF2B63C),
    spoiled: Color(0xFFFF7D7D),
    inconclusive: Color(0xFFA4B6BD),
    shadow: Color(0xFF000000),
  );

  /// Gentle elevation used by every card.
  List<BoxShadow> get cardShadow => [
    BoxShadow(
      color: shadow.withValues(alpha: dark ? 0.35 : 0.08),
      blurRadius: 18,
      offset: const Offset(0, 6),
    ),
  ];

  @override
  AppPalette copyWith({bool? dark}) =>
      dark == null || dark == this.dark ? this : (dark ? darkMode : light);

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return t < 0.5 ? this : other;
  }
}

extension AppPaletteContext on BuildContext {
  AppPalette get pal =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
}

/// Builds the themed look for the workspace (dashboard, history, inspection,
/// settings) in either brightness. Authentication screens keep `AppTheme.light`.
ThemeData workspaceTheme(Brightness brightness, {bool highContrast = false}) {
  final p = brightness == Brightness.dark
      ? AppPalette.darkMode
      : AppPalette.light;
  final ink = highContrast
      ? (p.dark ? Colors.white : const Color(0xFF031219))
      : p.ink;
  final muted = highContrast
      ? (p.dark ? const Color(0xFFD4E6EA) : const Color(0xFF2B4652))
      : p.muted;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: p.accent,
        brightness: brightness,
      ).copyWith(
        primary: p.accent,
        onPrimary: p.onAccent,
        secondary: p.accentDeep,
        surface: p.card,
        onSurface: ink,
        error: p.spoiled,
        outline: p.border,
      );
  final radius = BorderRadius.circular(14);
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: color, width: width),
      );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: 'AquaSans',
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: p.card,
    extensions: [p],
    textTheme: TextTheme(
      headlineLarge: TextStyle(
        color: ink,
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
      headlineMedium: TextStyle(
        color: ink,
        fontSize: 26,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
      titleLarge: TextStyle(
        color: ink,
        fontSize: 19,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: TextStyle(
        color: ink,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
      bodyLarge: TextStyle(color: ink, fontSize: 16, height: 1.4),
      bodyMedium: TextStyle(color: muted, fontSize: 14, height: 1.4),
      bodySmall: TextStyle(color: muted, fontSize: 12, height: 1.35),
      labelLarge: TextStyle(color: ink, fontWeight: FontWeight.w700),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.cardAlt,
      labelStyle: TextStyle(color: muted),
      hintStyle: TextStyle(color: muted.withValues(alpha: 0.8)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border(p.border),
      enabledBorder: border(p.border),
      focusedBorder: border(p.accent, 1.8),
      disabledBorder: border(p.border.withValues(alpha: 0.5)),
    ),
    cardTheme: CardThemeData(
      color: p.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      titleTextStyle: TextStyle(
        color: ink,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        fontFamily: 'AquaSans',
      ),
      contentTextStyle: TextStyle(
        color: muted,
        fontSize: 14,
        height: 1.4,
        fontFamily: 'AquaSans',
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.border),
      ),
      textStyle: TextStyle(color: ink, fontFamily: 'AquaSans'),
    ),
    dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.dark ? p.cardAlt : const Color(0xFF123F50),
      contentTextStyle: const TextStyle(
        color: Colors.white,
        fontFamily: 'AquaSans',
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? Colors.white : p.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? p.accent : p.cardAlt,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.transparent
            : p.border,
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: p.accent,
      thumbColor: p.accent,
      inactiveTrackColor: p.border,
      valueIndicatorColor: p.accentDeep,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      indicatorColor: p.accent.withValues(alpha: 0.2),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? p.accent : muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11,
          fontFamily: 'AquaSans',
          color: states.contains(WidgetState.selected) ? ink : muted,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent),
  );
}
