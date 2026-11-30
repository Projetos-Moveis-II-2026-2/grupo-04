import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:olimpus/core/providers.dart';
import 'package:olimpus/features/auth/domain/entities/app_user.dart';
import 'package:olimpus/features/auth/presentation/pages/credits_page.dart';
import 'package:olimpus/features/auth/presentation/pages/settings_page.dart';
import 'package:olimpus/features/auth/presentation/providers/auth_providers.dart';
import 'package:olimpus/features/profile/presentation/providers/profile_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/pump_app.dart';

void main() {
  group('CreditsPage Widget Tests', () {
    testWidgets('renderiza informações de atribuição do Storyset e arquivos', (
      tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: CreditsPage()));
      await tester.pumpAndSettle();

      expect(find.text('Créditos'), findsOneWidget);
      expect(find.text('Ilustrações'), findsOneWidget);
      expect(find.textContaining('Storyset'), findsWidgets);
      expect(find.textContaining('Freepik Company'), findsWidgets);
      expect(find.text('Ilustrações Utilizadas'), findsOneWidget);
      expect(find.textContaining('auth_login.svg'), findsOneWidget);
      expect(find.textContaining('auth_register.svg'), findsOneWidget);
    });

    testWidgets('SettingsPage possui item Créditos e navega para /credits', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final testUser = AppUser(
        id: 'user-123',
        email: 'atleta@olimpus.com',
        emailConfirmedAt: DateTime(2026, 1, 1),
      );

      final router = buildTestRouter(
        initialLocation: '/settings',
        routes: [
          GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
          GoRoute(path: '/credits', builder: (_, _) => const CreditsPage()),
        ],
      );

      await pumpApp(
        tester,
        router: router,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          currentUserProvider.overrideWithValue(testUser),
          userProfileProvider.overrideWith((ref) async => null),
        ],
      );
      await tester.pumpAndSettle();

      final creditsTile = find.widgetWithText(ListTile, 'Créditos');
      await tester.scrollUntilVisible(creditsTile, 100);
      expect(creditsTile, findsOneWidget);

      await tester.tap(creditsTile);
      await tester.pumpAndSettleBounded();

      expect(find.byType(CreditsPage), findsOneWidget);
    });
  });
}
