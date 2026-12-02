import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/core/providers/theme_provider.dart';
import 'package:olimpus/core/theme/app_colors.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  ProviderContainer createContainer() {
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('default theme is ThemeMode.dark', () {
    final container = createContainer();
    expect(container.read(themeProvider), ThemeMode.dark);
  });

  test('setThemeMode persists and updates state', () async {
    final container = createContainer();
    final notifier = container.read(themeProvider.notifier);

    await notifier.setThemeMode(ThemeMode.dark);
    expect(container.read(themeProvider), ThemeMode.dark);
    expect(prefs.getString('themeMode'), 'dark');
  });

  test('toggle switches between light and dark', () async {
    final container = createContainer();
    final notifier = container.read(themeProvider.notifier);

    await notifier.setThemeMode(ThemeMode.light);
    await notifier.toggle();
    expect(container.read(themeProvider), ThemeMode.dark);

    await notifier.toggle();
    expect(container.read(themeProvider), ThemeMode.light);
  });

  test('reads persisted value on build', () async {
    await prefs.setString('themeMode', 'light');
    final container = createContainer();
    expect(container.read(themeProvider), ThemeMode.light);
  });

  group('themePaletteProvider', () {
    test('default palette is AppColorPalette.green', () {
      final container = createContainer();
      expect(container.read(themePaletteProvider), AppColorPalette.green);
    });

    test('setPalette persists and updates state', () async {
      final container = createContainer();
      final notifier = container.read(themePaletteProvider.notifier);

      await notifier.setPalette(AppColorPalette.blue);
      expect(container.read(themePaletteProvider), AppColorPalette.blue);
      expect(prefs.getString('themePalette'), 'blue');

      await notifier.setPalette(AppColorPalette.purple);
      expect(container.read(themePaletteProvider), AppColorPalette.purple);
      expect(prefs.getString('themePalette'), 'purple');
    });

    test('reads persisted palette on build', () async {
      await prefs.setString('themePalette', 'purple');
      final container = createContainer();
      expect(container.read(themePaletteProvider), AppColorPalette.purple);
    });

    test('falls back to green when persisted palette is invalid', () async {
      await prefs.setString('themePalette', 'unknown');
      final container = createContainer();
      expect(container.read(themePaletteProvider), AppColorPalette.green);
    });
  });
}
