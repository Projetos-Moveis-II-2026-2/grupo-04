import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:olimpus/core/providers.dart';
import 'package:olimpus/features/auth/domain/entities/app_user.dart';
import 'package:olimpus/features/auth/domain/repositories/i_auth_repository.dart';
import 'package:olimpus/features/auth/presentation/pages/home_page.dart';
import 'package:olimpus/features/auth/presentation/pages/login_page.dart';
import 'package:olimpus/features/auth/presentation/pages/settings_page.dart';
import 'package:olimpus/features/auth/presentation/pages/splash_page.dart';
import 'package:olimpus/features/auth/presentation/providers/auth_providers.dart';
import 'package:olimpus/features/profile/presentation/pages/onboarding_page.dart';
import 'package:olimpus/features/profile/presentation/providers/profile_providers.dart';
import 'package:olimpus/features/progress/presentation/pages/progress_page.dart';
import 'package:olimpus/features/progress/presentation/providers/progress_providers.dart';
import 'package:olimpus/features/workout/presentation/pages/workout_list_page.dart';
import 'package:olimpus/router/app_router.dart';
import 'package:olimpus/router/scaffold_with_nav_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockAuthRepository extends Mock implements IAuthRepository {}

Widget createTestApp({
  required StreamController<AppUser?> authController,
  required MockAuthRepository mockAuthRepo,
  required SharedPreferences prefs,
  bool onboardingCompleted = true,
}) {
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      authRepositoryProvider.overrideWithValue(mockAuthRepo),
      authStateProvider.overrideWith((ref) => authController.stream),
      onboardingStatusProvider.overrideWith((ref) async => onboardingCompleted),
      templatesWithCompletedSessionsProvider.overrideWith(
        (ref) => Stream.value(const []),
      ),
      exercisesProgressForSelectedWorkoutProvider.overrideWith(
        (ref) => Stream.value(const []),
      ),
      hasDemoDataProgressionProvider.overrideWith((ref) => Stream.value(false)),
    ],
    child: Consumer(
      builder: (context, ref, _) {
        final router = ref.watch(appRouterProvider);
        return MaterialApp.router(routerConfig: router);
      },
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const authenticatedUser = AppUser(
    id: 'user-123',
    email: 'atleta@olimpus.com',
    emailConfirmedAt: null, // isEmailConfirmed é false
  );

  final confirmedUser = AppUser(
    id: 'user-456',
    email: 'confirmado@olimpus.com',
    emailConfirmedAt: DateTime.now(),
  );

  group('GoRouter redirect & navigation tests', () {
    late StreamController<AppUser?> authController;
    late MockAuthRepository mockAuthRepo;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({
        'onboarding_completed_user-456': true,
      });
      prefs = await SharedPreferences.getInstance();
      authController = StreamController<AppUser?>.broadcast();
      mockAuthRepo = MockAuthRepository();

      when(() => mockAuthRepo.authStateChanges())
          .thenAnswer((_) => authController.stream);
      when(() => mockAuthRepo.currentUser).thenReturn(null);
      when(() => mockAuthRepo.signOut()).thenAnswer((_) async {});
    });

    tearDown(() async {
      await authController.close();
    });

    testWidgets('exibe SplashPage inicialmente enquanto auth está carregando', (
      tester,
    ) async {
      await tester.pumpWidget(
        createTestApp(
          authController: authController,
          mockAuthRepo: mockAuthRepo,
          prefs: prefs,
        ),
      );

      // Não emitiu nada ainda -> estado de loading no Splash
      expect(find.byType(SplashPage), findsOneWidget);
    });

    testWidgets(
      'redireciona para LoginPage quando usuário não está autenticado',
      (tester) async {
        await tester.pumpWidget(
          createTestApp(
            authController: authController,
            mockAuthRepo: mockAuthRepo,
            prefs: prefs,
          ),
        );

        // Emite null (não autenticado)
        authController.add(null);
        await tester.pumpAndSettle();

        expect(find.byType(LoginPage), findsOneWidget);
      },
    );

    testWidgets(
      'redireciona para LoginPage se usuário tem email pendente de confirmação',
      (tester) async {
        await tester.pumpWidget(
          createTestApp(
            authController: authController,
            mockAuthRepo: mockAuthRepo,
            prefs: prefs,
          ),
        );

        // Emite usuário sem confirmação de email
        authController.add(authenticatedUser);
        await tester.pumpAndSettle();

        expect(find.byType(LoginPage), findsOneWidget);
      },
    );

    testWidgets(
      'redireciona para /home (HomePage dentro de ScaffoldWithNavBar) quando autenticado com email confirmado',
      (tester) async {
        await tester.pumpWidget(
          createTestApp(
            authController: authController,
            mockAuthRepo: mockAuthRepo,
            prefs: prefs,
          ),
        );

        authController.add(confirmedUser);
        await tester.pumpAndSettle();

        expect(find.byType(ScaffoldWithNavBar), findsOneWidget);
        expect(find.byType(HomePage), findsOneWidget);
        expect(find.text('confirmado@olimpus.com'), findsOneWidget);
      },
    );

    testWidgets(
      'ScaffoldWithNavBar possui as 4 abas corretas (Início, Treinos, Exercícios, Progresso)',
      (tester) async {
        await tester.pumpWidget(
          createTestApp(
            authController: authController,
            mockAuthRepo: mockAuthRepo,
            prefs: prefs,
          ),
        );

        authController.add(confirmedUser);
        await tester.pumpAndSettle();

        final navBar = find.byType(NavigationBar);
        expect(navBar, findsOneWidget);
        expect(
          find.descendant(of: navBar, matching: find.text('Início')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBar, matching: find.text('Treinos')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBar, matching: find.text('Exercícios')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBar, matching: find.text('Progresso')),
          findsOneWidget,
        );
      },
    );

    testWidgets('alterna entre as abas via BottomNavigationBar', (
      tester,
    ) async {
      await tester.pumpWidget(
        createTestApp(
          authController: authController,
          mockAuthRepo: mockAuthRepo,
          prefs: prefs,
        ),
      );

      authController.add(confirmedUser);
      await tester.pumpAndSettle();

      final navBar = find.byType(NavigationBar);

      // Inicialmente na aba Início
      expect(find.byType(HomePage), findsOneWidget);

      // Toca na aba Treinos
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Treinos')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutListPage), findsOneWidget);

      // Toca na aba Progresso
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Progresso')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ProgressPage), findsOneWidget);

      // Volta para a aba Início
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Início')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('navega para SettingsPage e abre sem o ScaffoldWithNavBar', (
      tester,
    ) async {
      await tester.pumpWidget(
        createTestApp(
          authController: authController,
          mockAuthRepo: mockAuthRepo,
          prefs: prefs,
        ),
      );

      authController.add(confirmedUser);
      await tester.pumpAndSettle();

      // Toca no botão de configurações na AppBar da HomePage
      final settingsIcon = find.byIcon(Icons.settings_outlined);
      expect(settingsIcon, findsOneWidget);
      await tester.tap(settingsIcon);
      await tester.pumpAndSettle();

      // Está na SettingsPage
      expect(find.byType(SettingsPage), findsOneWidget);
      // Barra inferior NÃO deve estar visível na tela de configurações
      expect(find.byType(NavigationBar), findsNothing);
    });

    testWidgets(
      'redireciona para OnboardingPage quando usuário autenticado possui onboarding pendente',
      (tester) async {
        await tester.pumpWidget(
          createTestApp(
            authController: authController,
            mockAuthRepo: mockAuthRepo,
            prefs: prefs,
            onboardingCompleted: false,
          ),
        );

        authController.add(confirmedUser);
        await tester.pumpAndSettle();

        expect(find.byType(OnboardingPage), findsOneWidget);
        expect(find.byType(ScaffoldWithNavBar), findsNothing);
      },
    );

    testWidgets(
      'redireciona para /home quando usuário com onboarding concluído tenta acessar /onboarding',
      (tester) async {
        await tester.pumpWidget(
          createTestApp(
            authController: authController,
            mockAuthRepo: mockAuthRepo,
            prefs: prefs,
            onboardingCompleted: true,
          ),
        );

        authController.add(confirmedUser);
        await tester.pumpAndSettle();

        expect(find.byType(HomePage), findsOneWidget);

        final router = ProviderScope.containerOf(
          tester.element(find.byType(HomePage)),
        ).read(appRouterProvider);

        router.go('/onboarding');
        await tester.pumpAndSettle();

        expect(find.byType(HomePage), findsOneWidget);
        expect(find.byType(OnboardingPage), findsNothing);
      },
    );

    testWidgets(
      'redireciona para LoginPage quando usuário não autenticado tenta acessar /onboarding',
      (tester) async {
        await tester.pumpWidget(
          createTestApp(
            authController: authController,
            mockAuthRepo: mockAuthRepo,
            prefs: prefs,
            onboardingCompleted: false,
          ),
        );

        authController.add(null);
        await tester.pumpAndSettle();

        expect(find.byType(LoginPage), findsOneWidget);

        final router = ProviderScope.containerOf(
          tester.element(find.byType(LoginPage)),
        ).read(appRouterProvider);

        router.go('/onboarding');
        await tester.pumpAndSettle();

        expect(find.byType(LoginPage), findsOneWidget);
        expect(find.byType(OnboardingPage), findsNothing);
      },
    );
  });

  // ── #84: restauração, renovação e expiração da sessão ──
  //
  // Aqui o authStateProvider NÃO é sobrescrito: o estado vem do repositório
  // (como no app), e o binding de expiração é observado como no MainApp.
  group('ciclo de vida da sessão (#84)', () {
    late StreamController<AppUser?> authController;
    late StreamController<void> expiredController;
    late MockAuthRepository mockAuthRepo;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({
        'onboarding_completed_user-456': true,
      });
      prefs = await SharedPreferences.getInstance();
      authController = StreamController<AppUser?>.broadcast();
      expiredController = StreamController<void>.broadcast();
      mockAuthRepo = MockAuthRepository();
      when(() => mockAuthRepo.authStateChanges())
          .thenAnswer((_) => authController.stream);
      when(() => mockAuthRepo.sessionExpired())
          .thenAnswer((_) => expiredController.stream);
      when(() => mockAuthRepo.currentUser).thenReturn(null);
    });

    tearDown(() async {
      await authController.close();
      await expiredController.close();
    });

    Widget app() => ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authRepositoryProvider.overrideWithValue(mockAuthRepo),
        onboardingStatusProvider.overrideWith((ref) async => true),
        templatesWithCompletedSessionsProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
        exercisesProgressForSelectedWorkoutProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
        hasDemoDataProgressionProvider.overrideWith(
          (ref) => Stream.value(false),
        ),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          ref.watch(sessionExpiryBindingProvider);
          return MaterialApp.router(routerConfig: ref.watch(appRouterProvider));
        },
      ),
    );

    testWidgets(
      'fechar e reabrir o app: sessão persistida é restaurada direto na Home',
      (tester) async {
        // 1ª abertura: login feito, usuário na Home.
        await tester.pumpWidget(app());
        authController.add(confirmedUser);
        await tester.pumpAndSettle();
        expect(find.byType(HomePage), findsOneWidget);

        // "Kill process": descarta toda a árvore e os providers.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();

        // Reabertura: o SDK restaura a sessão salva (initialSession).
        await tester.pumpWidget(app());
        expect(find.byType(SplashPage), findsOneWidget);
        authController.add(confirmedUser);
        await tester.pumpAndSettle();

        expect(find.byType(HomePage), findsOneWidget);
        expect(find.byType(LoginPage), findsNothing);
      },
    );

    testWidgets(
      'renovação do token mantém o usuário onde está (sem redirecionar)',
      (tester) async {
        await tester.pumpWidget(app());
        authController.add(confirmedUser);
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.settings_outlined).first);
        await tester.pumpAndSettle();
        expect(find.byType(SettingsPage), findsOneWidget);

        // tokenRefreshed entrega um usuário igual (novo objeto).
        authController.add(
          AppUser(
            id: confirmedUser.id,
            email: confirmedUser.email,
            emailConfirmedAt: confirmedUser.emailConfirmedAt,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(SettingsPage), findsOneWidget);
      },
    );

    testWidgets(
      'refresh token expirado/revogado → /login com aviso de sessão expirada',
      (tester) async {
        await tester.pumpWidget(app());
        authController.add(confirmedUser);
        await tester.pumpAndSettle();
        expect(find.byType(HomePage), findsOneWidget);

        // SDK: signedOut(sessionExpired) → sessão removida.
        expiredController.add(null);
        authController.add(null);
        await tester.pumpAndSettle();

        expect(find.byType(LoginPage), findsOneWidget);
        expect(
          find.byKey(const ValueKey('session-expired-banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Sua sessão expirou'), findsOneWidget);

        await tester.tap(find.byTooltip('Fechar aviso'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('session-expired-banner')),
          findsNothing,
        );
      },
    );

    testWidgets('logout feito pelo usuário não mostra o aviso', (tester) async {
      await tester.pumpWidget(app());
      authController.add(confirmedUser);
      await tester.pumpAndSettle();

      authController.add(null);
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('session-expired-banner')),
        findsNothing,
      );
    });
  });
}
