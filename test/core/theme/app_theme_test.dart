import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/core/theme/app_colors.dart';
import 'package:olimpus/core/theme/app_theme.dart';

void main() {
  group('AppTheme', () {
    test('light e dark padrão utilizam a paleta verde', () {
      expect(
        AppTheme.light.colorScheme.primary,
        AppTheme.lightFor(AppColorPalette.green).colorScheme.primary,
      );
      expect(
        AppTheme.dark.colorScheme.primary,
        AppTheme.darkFor(AppColorPalette.green).colorScheme.primary,
      );
    });

    test('tema claro aplica superfícies claras (#F7FAF7 e #FFFFFF)', () {
      for (final palette in AppColorPalette.values) {
        final theme = AppTheme.lightFor(palette);
        expect(theme.brightness, Brightness.light);
        expect(theme.scaffoldBackgroundColor, AppColors.lightBackground);
        expect(theme.colorScheme.surface, AppColors.lightBackground);
        expect(theme.cardTheme.color, AppColors.lightSurface);
      }
    });

    test(
      'tema escuro aplica fundo preto absoluto (#000000) e cards #0D0D10',
      () {
        for (final palette in AppColorPalette.values) {
          final theme = AppTheme.darkFor(palette);
          expect(theme.brightness, Brightness.dark);
          expect(theme.scaffoldBackgroundColor, AppColors.darkBackground);
          expect(theme.colorScheme.surface, AppColors.darkBackground);
          expect(theme.colorScheme.surfaceContainerLow, AppColors.darkCard);
          expect(
            theme.colorScheme.surfaceContainerHigh,
            AppColors.darkSurfaceContainerHigh,
          );
          expect(theme.cardTheme.color, AppColors.darkCard);
        }
      },
    );

    test('cada paleta gera um ColorScheme primário distinto', () {
      final lightPrimaries = AppColorPalette.values
          .map((p) => AppTheme.lightFor(p).colorScheme.primary)
          .toSet();
      final darkPrimaries = AppColorPalette.values
          .map((p) => AppTheme.darkFor(p).colorScheme.primary)
          .toSet();

      expect(lightPrimaries.length, AppColorPalette.values.length);
      expect(darkPrimaries.length, AppColorPalette.values.length);
    });
  });
}
