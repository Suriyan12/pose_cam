import 'package:flutter/material.dart';

/// PoseCam design tokens: a dark photography-studio palette.
abstract final class PoseCamColors {
  static const Color black = Color(0xFF000000);
  static const Color charcoal = Color(0xFF121212);
  static const Color surface = Color(0xFF1C1C1E);
  static const Color divider = Color(0xFF2C2C2E);
  static const Color primary = Color(0xFFFFFFFF);
  static const Color secondary = Color(0xFF9A9AA0);
  static const Color accent = Color(0xFFFFD60A); // focus / active indicators only
  static const Color error = Color(0xFFFF453A);
}

abstract final class PoseCamTheme {
  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: PoseCamColors.primary,
      onPrimary: PoseCamColors.black,
      secondary: PoseCamColors.secondary,
      onSecondary: PoseCamColors.black,
      surface: PoseCamColors.charcoal,
      onSurface: PoseCamColors.primary,
      error: PoseCamColors.error,
      onError: PoseCamColors.black,
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: PoseCamColors.black,
      dividerColor: PoseCamColors.divider,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: PoseCamColors.primary,
        displayColor: PoseCamColors.primary,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: PoseCamColors.black,
        foregroundColor: PoseCamColors.primary,
        elevation: 0,
        centerTitle: false,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: PoseCamColors.surface,
        contentTextStyle: TextStyle(color: PoseCamColors.primary),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
