import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:olimpus/features/auth/presentation/pages/confirmation_pending_page.dart';
import 'package:olimpus/features/auth/presentation/providers/auth_notifier.dart';

import '../../../../helpers/fake_auth_notifier.dart';
import '../../../../helpers/pump_app.dart';

class _TestAuthNotifier extends FakeAuthNotifier {
  _TestAuthNotifier({this.onResend});

  final Future<void> Function(String email)? onResend;
  final List<String> resendCalls = [];

  @override
  Future<void> resendConfirmation(String email) async {
    resendCalls.add(email);
    if (onResend != null) {
      await onResend!(email);
    }
  }
}

void main() {
  group('ConfirmationPendingPage Widget Tests', () {
    testWidgets('renderiza marca, ilustração, email e botões', (tester) async {
      final fakeAuth = _TestAuthNotifier();

      await pumpApp(
        tester,
        child: const ConfirmationPendingPage(email: 'atleta@olimpus.com'),
        overrides: [authNotifierProvider.overrideWith(() => fakeAuth)],
      );
      await tester.pump();

      expect(find.text('Confirme seu e-mail'), findsOneWidget);
      expect(
        find.text('Enviamos um link de confirmação para:\natleta@olimpus.com'),
        findsOneWidget,
      );
      expect(find.textContaining('Aguarde 60 s para reenviar'), findsOneWidget);
      expect(
        find.widgetWithText(TextButton, 'Já confirmei, fazer login'),
        findsOneWidget,
      );
    });

    testWidgets('timer decrementa cooldown até liberar botão de reenvio', (
      tester,
    ) async {
      final fakeAuth = _TestAuthNotifier(onResend: (_) async {});

      await pumpApp(
        tester,
        child: const ConfirmationPendingPage(email: 'atleta@olimpus.com'),
        overrides: [authNotifierProvider.overrideWith(() => fakeAuth)],
      );
      await tester.pump();

      // Botão inicialmente desabilitado
      final initialButton = tester.widget<ElevatedButton>(
        find.byType(ElevatedButton),
      );
      expect(initialButton.onPressed, isNull);

      // Avança 60 segundos
      await tester.pump(const Duration(seconds: 60));

      expect(find.text('Reenviar e-mail'), findsOneWidget);
      final enabledButton = tester.widget<ElevatedButton>(
        find.byType(ElevatedButton),
      );
      expect(enabledButton.onPressed, isNotNull);

      // Clica para reenviar
      await tester.tap(find.widgetWithText(ElevatedButton, 'Reenviar e-mail'));
      await tester.pump();

      expect(fakeAuth.resendCalls, ['atleta@olimpus.com']);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('E-mail reenviado com sucesso!'), findsOneWidget);
    });

    testWidgets('exibe erro no SnackBar se reenvio falhar', (tester) async {
      final fakeAuth = _TestAuthNotifier(
        onResend: (_) async => throw Exception('falha de rede'),
      );

      await pumpApp(
        tester,
        child: const ConfirmationPendingPage(email: 'atleta@olimpus.com'),
        overrides: [authNotifierProvider.overrideWith(() => fakeAuth)],
      );
      await tester.pump();

      await tester.pump(const Duration(seconds: 60));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Reenviar e-mail'));
      await tester.pump();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.text('Erro ao reenviar e-mail. Tente novamente mais tarde.'),
        findsOneWidget,
      );
    });

    testWidgets('link navega para /login', (tester) async {
      final fakeAuth = _TestAuthNotifier();
      final router = buildTestRouter(
        initialLocation: '/confirmation?email=atleta@olimpus.com',
        routes: [
          GoRoute(
            path: '/confirmation',
            builder: (_, state) => ConfirmationPendingPage(
              email: state.uri.queryParameters['email'] ?? '',
            ),
          ),
          GoRoute(
            path: '/login',
            builder: (_, _) => const Scaffold(body: Text('Tela Login')),
          ),
        ],
      );

      await pumpApp(
        tester,
        router: router,
        overrides: [authNotifierProvider.overrideWith(() => fakeAuth)],
      );
      await tester.pump();

      await tester.tap(
        find.widgetWithText(TextButton, 'Já confirmei, fazer login'),
      );
      await tester.pumpAndSettleBounded();

      expect(find.text('Tela Login'), findsOneWidget);
    });
  });
}
