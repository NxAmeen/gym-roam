import 'package:material_ui/material_ui.dart';

/// Working name, kept here so it is quick to change.
const appName = 'Gym Roam';

/// The headline font. Body text uses Barlow.
const condensedFont = 'BarlowCondensed';

abstract final class AppColors {
  static const cobalt = Color(0xFF1F2FE0);
  static const night = Color(0xFF0E1240);
  static const tangerine = Color(0xFFFF5A1F);
  static const chalk = Color(0xFFF4F5FB);
  static const muted = Color(0xFF5B5F85);
  static const line = Color(0xFFD5D8EA);
}

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.cobalt).copyWith(
    primary: AppColors.cobalt,
    onPrimary: Colors.white,
    secondaryContainer: const Color(0xFFE2E4FB),
    onSecondaryContainer: AppColors.night,
    surface: AppColors.chalk,
    onSurface: AppColors.night,
    onSurfaceVariant: AppColors.muted,
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Barlow');
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  const buttonSize = Size(64, 48);
  return base.copyWith(
    scaffoldBackgroundColor: AppColors.chalk,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.chalk,
      foregroundColor: AppColors.night,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: condensedFont,
        fontWeight: FontWeight.w700,
        fontSize: 28,
        color: AppColors.night,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: buttonSize, shape: buttonShape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: buttonSize, shape: buttonShape),
    ),
  );
}
