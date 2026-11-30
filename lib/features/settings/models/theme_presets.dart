import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';

/// A predefined color theme. Each preset is either light or dark on its own;
/// applying it also sets the dark-mode switch. [counterpartId] names the theme
/// the dark-mode switch jumps to (light <-> dark), if there is one.
class ThemePreset {
  final String id;
  final bool isDark;
  final String? counterpartId;
  final Color primary;
  final Color onPrimary;
  final Color secondary;
  final Color onSecondary;
  final Color surface;
  final Color onSurface;
  final Color error;
  final Color onError;

  const ThemePreset({
    required this.id,
    required this.isDark,
    this.counterpartId,
    required this.primary,
    required this.onPrimary,
    required this.secondary,
    required this.onSecondary,
    required this.surface,
    required this.onSurface,
    required this.error,
    required this.onError,
  });

  ColorScheme toColorScheme() => ColorScheme(
        brightness: isDark ? Brightness.dark : Brightness.light,
        primary: primary,
        onPrimary: onPrimary,
        secondary: secondary,
        onSecondary: onSecondary,
        surface: surface,
        onSurface: onSurface,
        error: error,
        onError: onError,
      );

  /// True if the given colors are exactly this preset's colors.
  bool matches({
    required Color primary,
    required Color onPrimary,
    required Color secondary,
    required Color onSecondary,
    required Color surface,
    required Color onSurface,
    required Color error,
    required Color onError,
  }) =>
      primary.toARGB32() == this.primary.toARGB32() &&
      onPrimary.toARGB32() == this.onPrimary.toARGB32() &&
      secondary.toARGB32() == this.secondary.toARGB32() &&
      onSecondary.toARGB32() == this.onSecondary.toARGB32() &&
      surface.toARGB32() == this.surface.toARGB32() &&
      onSurface.toARGB32() == this.onSurface.toARGB32() &&
      error.toARGB32() == this.error.toARGB32() &&
      onError.toARGB32() == this.onError.toARGB32();

  ThemePreset? get counterpart =>
      counterpartId == null ? null : themePresetById(counterpartId!);

  String label(AppLocalizations l) => switch (id) {
        'classic' => l.theme_classic,
        'relaxing_blue' => l.relaxing_blue,
        'frog_green' => l.theme_frog_green,
        'paper' => l.theme_paper,
        'lavender' => l.theme_lavender,
        'solarized_light' => l.theme_solarized_light,
        'nord' => l.theme_nord,
        'solarized_dark' => l.theme_solarized_dark,
        'midnight' => l.theme_midnight,
        'dracula' => l.theme_dracula,
        'retrowave' => l.retrowave,
        'matrix' => l.enter_matrix,
        'high_contrast' => l.theme_high_contrast,
        _ => id,
      };
}

ThemePreset? themePresetById(String id) {
  for (final p in themePresets) {
    if (p.id == id) return p;
  }
  return null;
}

/// Light themes first, then dark ones.
const List<ThemePreset> themePresets = [
  // ---- light ----
  ThemePreset(
    id: 'classic',
    isDark: false,
    counterpartId: 'midnight',
    primary: Color(0xFF1976D2),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFFE3F2FD),
    onSecondary: Color(0xFF0D47A1),
    surface: Color(0xFFFFFFFF),
    onSurface: Color(0xFF212121),
    error: Color(0xFFD32F2F),
    onError: Color(0xFFFFFFFF),
  ),
  ThemePreset(
    id: 'relaxing_blue',
    isDark: false,
    counterpartId: 'nord',
    primary: Color(0xFF4A7AA6),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFFDCE8F2),
    onSecondary: Color(0xFF2C4A63),
    surface: Color(0xFFF4F8FB),
    onSurface: Color(0xFF263645),
    error: Color(0xFFC62828),
    onError: Color(0xFFFFFFFF),
  ),
  ThemePreset(
    id: 'frog_green',
    isDark: false,
    counterpartId: 'matrix',
    primary: Color(0xFF3E8E41),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFFDCEFD8),
    onSecondary: Color(0xFF1E4620),
    surface: Color(0xFFF5FAF2),
    onSurface: Color(0xFF1F2A1F),
    error: Color(0xFFC62828),
    onError: Color(0xFFFFFFFF),
  ),
  ThemePreset(
    id: 'paper',
    isDark: false,
    primary: Color(0xFF8D6E63),
    onPrimary: Color(0xFFFFF8EC),
    secondary: Color(0xFFEADFC8),
    onSecondary: Color(0xFF4E3B2A),
    surface: Color(0xFFFBF5E9),
    onSurface: Color(0xFF3E2F23),
    error: Color(0xFFB3261E),
    onError: Color(0xFFFFFFFF),
  ),
  ThemePreset(
    id: 'lavender',
    isDark: false,
    counterpartId: 'dracula',
    primary: Color(0xFF7E57C2),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFFEDE7F6),
    onSecondary: Color(0xFF4527A0),
    surface: Color(0xFFFAF7FD),
    onSurface: Color(0xFF2E2440),
    error: Color(0xFFC62828),
    onError: Color(0xFFFFFFFF),
  ),
  ThemePreset(
    id: 'solarized_light',
    isDark: false,
    counterpartId: 'solarized_dark',
    primary: Color(0xFF268BD2),
    onPrimary: Color(0xFFFDF6E3),
    secondary: Color(0xFFEEE8D5),
    onSecondary: Color(0xFF586E75),
    surface: Color(0xFFFDF6E3),
    onSurface: Color(0xFF586E75),
    error: Color(0xFFDC322F),
    onError: Color(0xFFFDF6E3),
  ),
  // ---- dark ----
  ThemePreset(
    id: 'nord',
    isDark: true,
    counterpartId: 'relaxing_blue',
    primary: Color(0xFF88C0D0),
    onPrimary: Color(0xFF2E3440),
    secondary: Color(0xFF3B4252),
    onSecondary: Color(0xFFD8DEE9),
    surface: Color(0xFF2E3440),
    onSurface: Color(0xFFECEFF4),
    error: Color(0xFFBF616A),
    onError: Color(0xFFECEFF4),
  ),
  ThemePreset(
    id: 'solarized_dark',
    isDark: true,
    counterpartId: 'solarized_light',
    primary: Color(0xFF268BD2),
    onPrimary: Color(0xFFFDF6E3),
    secondary: Color(0xFF073642),
    onSecondary: Color(0xFF93A1A1),
    surface: Color(0xFF002B36),
    onSurface: Color(0xFF93A1A1),
    error: Color(0xFFDC322F),
    onError: Color(0xFFFDF6E3),
  ),
  ThemePreset(
    id: 'midnight',
    isDark: true,
    counterpartId: 'classic',
    primary: Color(0xFF5C9DFF),
    onPrimary: Color(0xFF0B1220),
    secondary: Color(0xFF1E2738),
    onSecondary: Color(0xFFC9D4E5),
    surface: Color(0xFF121826),
    onSurface: Color(0xFFE3E8F0),
    error: Color(0xFFFF6B6B),
    onError: Color(0xFF1A0000),
  ),
  ThemePreset(
    id: 'dracula',
    isDark: true,
    counterpartId: 'lavender',
    primary: Color(0xFFBD93F9),
    onPrimary: Color(0xFF282A36),
    secondary: Color(0xFF44475A),
    onSecondary: Color(0xFFF8F8F2),
    surface: Color(0xFF282A36),
    onSurface: Color(0xFFF8F8F2),
    error: Color(0xFFFF5555),
    onError: Color(0xFF282A36),
  ),
  ThemePreset(
    id: 'retrowave',
    isDark: true,
    primary: Color(0xFFFF3C8E),
    onPrimary: Color(0xFF1A0B2E),
    secondary: Color(0xFF3B1F5C),
    onSecondary: Color(0xFFFFB86B),
    surface: Color(0xFF241734),
    onSurface: Color(0xFF72F1F8),
    error: Color(0xFFFF5370),
    onError: Color(0xFF1A0B2E),
  ),
  ThemePreset(
    id: 'matrix',
    isDark: true,
    counterpartId: 'frog_green',
    primary: Color(0xFF0F2A14),
    onPrimary: Color(0xFF39FF14),
    secondary: Color(0xFF102016),
    onSecondary: Color(0xFF7CFC9A),
    surface: Color(0xFF0A0F0A),
    onSurface: Color(0xFF33FF66),
    error: Color(0xFFFF4D4D),
    onError: Color(0xFF000000),
  ),
  ThemePreset(
    id: 'high_contrast',
    isDark: true,
    primary: Color(0xFFFFD600),
    onPrimary: Color(0xFF000000),
    secondary: Color(0xFF000000),
    onSecondary: Color(0xFFFFD600),
    surface: Color(0xFF000000),
    onSurface: Color(0xFFFFFFFF),
    error: Color(0xFFFF6E6E),
    onError: Color(0xFF000000),
  ),
];
