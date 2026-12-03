import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// PoseCam design tokens: a dark photography-studio palette. White is for primary controls,
/// grey for secondary information, and the single accent (amber) only marks *active* state
/// (focus lock, manual values, selected panel) so it never competes with the photo.
abstract final class PoseCamColors {
  static const Color black = Color(0xFF000000);
  static const Color charcoal = Color(0xFF111113);
  static const Color surface = Color(0xFF1C1C1E);
  static const Color surfaceHigh = Color(0xFF2A2A2D);
  static const Color divider = Color(0xFF2C2C2E);
  static const Color primary = Color(0xFFFFFFFF);
  static const Color secondary = Color(0xFF9A9AA0);
  static const Color tertiary = Color(0xFF636366);
  static const Color accent = Color(0xFFFFD60A);
  static const Color error = Color(0xFFFF453A);

  /// Translucent scrim for labels drawn over the live preview.
  static const Color scrim = Color(0x8C000000);
}

/// Spacing scale (logical pixels).
abstract final class PoseCamSpace {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 16;
  static const double l = 24;
  static const double xl = 32;
}

abstract final class PoseCamText {
  /// Small caps-style label for section headers and chips.
  static const TextStyle label = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.4,
    color: PoseCamColors.secondary,
  );

  /// Numeric readouts over the preview (tabular figures so values don't jitter).
  static const TextStyle readout = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w500,
    color: PoseCamColors.primary,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle caption = TextStyle(fontSize: 12, color: PoseCamColors.secondary, height: 1.35);
}

abstract final class PoseCamTheme {
  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: PoseCamColors.primary,
      onPrimary: PoseCamColors.black,
      secondary: PoseCamColors.secondary,
      onSecondary: PoseCamColors.black,
      tertiary: PoseCamColors.accent,
      onTertiary: PoseCamColors.black,
      surface: PoseCamColors.charcoal,
      onSurface: PoseCamColors.primary,
      onSurfaceVariant: PoseCamColors.secondary,
      surfaceContainerHighest: PoseCamColors.surfaceHigh,
      surfaceContainerHigh: PoseCamColors.surface,
      surfaceContainer: PoseCamColors.surface,
      outline: PoseCamColors.tertiary,
      outlineVariant: PoseCamColors.divider,
      error: PoseCamColors.error,
      onError: PoseCamColors.black,
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: PoseCamColors.black,
      dividerColor: PoseCamColors.divider,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
    );
    final text = base.textTheme
        .apply(bodyColor: PoseCamColors.primary, displayColor: PoseCamColors.primary)
        .copyWith(
          headlineMedium: base.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: -0.5,
            color: PoseCamColors.primary,
          ),
          titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.2),
          titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        );
    const pill = StadiumBorder();
    return base.copyWith(
      textTheme: text,
      appBarTheme: const AppBarTheme(
        backgroundColor: PoseCamColors.black,
        foregroundColor: PoseCamColors.primary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: PoseCamColors.primary,
          foregroundColor: PoseCamColors.black,
          disabledBackgroundColor: PoseCamColors.surfaceHigh,
          shape: pill,
          minimumSize: const Size(64, 48),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0.2),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: PoseCamColors.primary,
          side: const BorderSide(color: PoseCamColors.tertiary),
          shape: pill,
          minimumSize: const Size(64, 44),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: PoseCamColors.primary, shape: pill),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: PoseCamColors.primary)),
      sliderTheme: const SliderThemeData(
        trackHeight: 2,
        activeTrackColor: PoseCamColors.primary,
        inactiveTrackColor: PoseCamColors.divider,
        thumbColor: PoseCamColors.primary,
        overlayColor: Color(0x22FFFFFF),
        valueIndicatorColor: PoseCamColors.surfaceHigh,
        valueIndicatorTextStyle: TextStyle(color: PoseCamColors.primary),
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: RoundSliderOverlayShape(overlayRadius: 16),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? PoseCamColors.black : PoseCamColors.secondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? PoseCamColors.primary : PoseCamColors.surfaceHigh,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: PoseCamColors.secondary,
        textColor: PoseCamColors.primary,
        contentPadding: EdgeInsets.symmetric(horizontal: PoseCamSpace.m),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: PoseCamColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(20))),
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: PoseCamColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: PoseCamColors.surfaceHigh,
        contentTextStyle: TextStyle(color: PoseCamColors.primary, fontSize: 14),
        actionTextColor: PoseCamColors.accent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
        insetPadding: EdgeInsets.fromLTRB(PoseCamSpace.m, 0, PoseCamSpace.m, 120),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: PoseCamColors.primary),
      dividerTheme: const DividerThemeData(color: PoseCamColors.divider, thickness: 1, space: 1),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
      ),
    );
  }
}
