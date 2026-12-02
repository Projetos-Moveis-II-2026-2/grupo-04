import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Temas claro e preto do app, gerados dinamicamente por [AppColorPalette].
abstract final class AppTheme {
  static ThemeData get light => lightFor(AppColorPalette.green);

  static ThemeData get dark => darkFor(AppColorPalette.green);

  /// Gera o tema claro para a [palette] escolhida.
  static ThemeData lightFor(AppColorPalette palette) =>
      _from(Brightness.light, palette);

  /// Gera o tema escuro (fundo preto) para a [palette] escolhida.
  static ThemeData darkFor(AppColorPalette palette) =>
      _from(Brightness.dark, palette);

  static ThemeData _from(Brightness brightness, AppColorPalette palette) {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: palette.seed,
      brightness: brightness,
    );

    if (brightness == Brightness.dark) {
      final colorScheme = baseScheme.copyWith(
        surface: AppColors.darkBackground,
        surfaceContainerLowest: AppColors.darkBackground,
        surfaceContainerLow: AppColors.darkCard,
        surfaceContainer: AppColors.darkCard,
        surfaceContainerHigh: AppColors.darkSurfaceContainerHigh,
        surfaceContainerHighest: AppColors.darkSurfaceContainerHigh,
        outlineVariant: AppColors.darkDivider,
      );

      return ThemeData(
        colorScheme: colorScheme,
        scaffoldBackgroundColor: AppColors.darkBackground,
        appBarTheme: const AppBarTheme(
          backgroundColor: AppColors.darkBackground,
          surfaceTintColor: Colors.transparent,
        ),
        cardTheme: const CardThemeData(color: AppColors.darkCard),
        dialogTheme: const DialogThemeData(
          backgroundColor: AppColors.darkSurfaceContainerHigh,
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: AppColors.darkCard,
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: AppColors.darkCard,
        ),
        dividerTheme: const DividerThemeData(color: AppColors.darkDivider),
      );
    }

    final colorScheme = baseScheme.copyWith(
      surface: AppColors.lightBackground,
      surfaceContainerLowest: AppColors.lightSurface,
      surfaceContainerLow: AppColors.lightSurface,
      surfaceContainer: AppColors.lightSurfaceContainer,
    );

    return ThemeData(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.lightBackground,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.lightBackground,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: const CardThemeData(color: AppColors.lightSurface),
    );
  }
}
