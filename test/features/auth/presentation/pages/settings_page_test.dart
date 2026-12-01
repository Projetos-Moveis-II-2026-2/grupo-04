import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/core/providers.dart';
import 'package:olimpus/core/theme/app_colors.dart';
import 'package:olimpus/features/auth/domain/entities/app_user.dart';
import 'package:olimpus/features/auth/presentation/pages/settings_page.dart';
import 'package:olimpus/features/auth/presentation/providers/auth_providers.dart';
import 'package:olimpus/features/profile/domain/entities/user_profile.dart';
import 'package:olimpus/features/profile/presentation/providers/profile_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;

  final testUser = AppUser(
    id: 'user-123',
    email: 'atleta@olimpus.com',
    emailConfirmedAt: DateTime(2026, 1, 1),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  testWidgets(
    'SettingsPage exibe nome do perfil e e-mail quando profile existe',
    (tester) async {
      const testProfile = UserProfile(
        id: 'user-123',
        displayName: 'Matheus Campeão',
        bodyWeightKg: 80.0,
        dailyWaterGoalMl: 2500,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            currentUserProvider.overrideWithValue(testUser),
            userProfileProvider.overrideWith((ref) async => testProfile),
          ],
          child: const MaterialApp(home: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Matheus Campeão'), findsOneWidget);
      expect(find.text('atleta@olimpus.com'), findsOneWidget);
    },
  );

  testWidgets(
    'SettingsPage exibe rótulo Conta e e-mail quando displayName não está disponível',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            currentUserProvider.overrideWithValue(testUser),
            userProfileProvider.overrideWith((ref) async => null),
          ],
          child: const MaterialApp(home: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Conta'), findsOneWidget);
      expect(find.text('atleta@olimpus.com'), findsOneWidget);
    },
  );

  testWidgets('configura tempo padrão e início automático do descanso (#41)', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          currentUserProvider.overrideWithValue(testUser),
          userProfileProvider.overrideWith((ref) async => null),
        ],
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    final tile = find.byKey(const ValueKey('settings-rest-seconds'));
    await tester.scrollUntilVisible(tile, 100);
    expect(find.text('90 segundos'), findsOneWidget);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    // Arrasta até o fim: limitado a 180 s.
    await tester.drag(
      find.byKey(const ValueKey('rest-seconds-slider')),
      const Offset(600, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(find.text('180 segundos'), findsOneWidget);
    expect(prefs.getInt('rest_timer_seconds'), 180);

    await tester.tap(find.text('Iniciar descanso ao concluir série'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('rest_timer_auto_start'), isFalse);
  });

  testWidgets('exibe e permite alternar entre claro/preto e paletas de cor', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        currentUserProvider.overrideWithValue(testUser),
        userProfileProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cor do tema'), findsOneWidget);
    expect(find.text('Verde'), findsOneWidget);
    expect(find.text('Azul'), findsOneWidget);
    expect(find.text('Roxo'), findsOneWidget);
    expect(container.read(themePaletteProvider), AppColorPalette.green);

    await tester.tap(find.byKey(const ValueKey('palette-option-blue')));
    await tester.pumpAndSettle();
    expect(container.read(themePaletteProvider), AppColorPalette.blue);
    expect(prefs.getString('themePalette'), 'blue');

    await tester.tap(find.byKey(const ValueKey('palette-option-purple')));
    await tester.pumpAndSettle();
    expect(container.read(themePaletteProvider), AppColorPalette.purple);
    expect(prefs.getString('themePalette'), 'purple');

    // Tema padrão é preto (ThemeMode.dark); alterna para claro e volta para preto
    expect(container.read(themeProvider), ThemeMode.dark);
    expect(find.text('Modo Preto'), findsOneWidget);

    final themeTile = find.byKey(const ValueKey('settings-theme-mode'));
    await tester.tap(
      find.descendant(of: themeTile, matching: find.byType(Switch)),
    );
    await tester.pumpAndSettle();
    expect(container.read(themeProvider), ThemeMode.light);
    expect(find.text('Modo Claro'), findsOneWidget);

    await tester.tap(
      find.descendant(of: themeTile, matching: find.byType(Switch)),
    );
    await tester.pumpAndSettle();
    expect(container.read(themeProvider), ThemeMode.dark);
    expect(find.text('Modo Preto'), findsOneWidget);
  });
}
