import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_colors.dart';

const _kThemeModeKey = 'themeMode';
const _kThemePaletteKey = 'themePalette';

/// Provider de SharedPreferences (async → inicializado no main).
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError(
    'sharedPreferencesProvider must be overridden with a real instance',
  );
});

/// Gerencia o ThemeMode (padrão escuro/preto, alternável com claro) com persistência local.
class ThemeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final stored = prefs.getString(_kThemeModeKey);
    return _fromString(stored);
  }

  /// Alterna para o [mode] informado e persiste a escolha.
  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(_kThemeModeKey, mode.name);
  }

  /// Atalho: alterna entre claro e escuro.
  Future<void> toggle() async {
    final next = state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    await setThemeMode(next);
  }

  static ThemeMode _fromString(String? value) {
    return switch (value) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
  }
}

final themeProvider = NotifierProvider<ThemeNotifier, ThemeMode>(
  ThemeNotifier.new,
);

/// Gerencia a paleta de cores do tema ([AppColorPalette]) com persistência local.
class ThemePaletteNotifier extends Notifier<AppColorPalette> {
  @override
  AppColorPalette build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final stored = prefs.getString(_kThemePaletteKey);
    return _fromString(stored);
  }

  /// Atualiza para a [palette] informada e persiste a escolha.
  Future<void> setPalette(AppColorPalette palette) async {
    state = palette;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(_kThemePaletteKey, palette.name);
  }

  static AppColorPalette _fromString(String? value) {
    return switch (value) {
      'blue' => AppColorPalette.blue,
      'purple' => AppColorPalette.purple,
      _ => AppColorPalette.green,
    };
  }
}

final themePaletteProvider =
    NotifierProvider<ThemePaletteNotifier, AppColorPalette>(
      ThemePaletteNotifier.new,
    );
