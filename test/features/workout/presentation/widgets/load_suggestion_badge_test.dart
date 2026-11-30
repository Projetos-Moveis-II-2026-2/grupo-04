import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/core/theme/app_theme.dart';
import 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart';
import 'package:olimpus/features/workout/domain/repositories/i_load_suggestion_repository.dart';
import 'package:olimpus/features/workout/presentation/providers/suggestion_provider.dart';
import 'package:olimpus/features/workout/presentation/widgets/load_suggestion_badge.dart';

class _FakeLoadSuggestionRepository implements ILoadSuggestionRepository {
  _FakeLoadSuggestionRepository(this.handler);

  Future<LoadSuggestionResult> Function({
    required String userId,
    required String exerciseId,
  })
  handler;

  int callCount = 0;

  @override
  Future<LoadSuggestionResult> getSuggestion({
    required String userId,
    required String exerciseId,
  }) {
    callCount++;
    return handler(userId: userId, exerciseId: exerciseId);
  }
}

void main() {
  final fetchedAt = DateTime(2026, 11, 20, 10, 0);
  final nextAvailableAt = DateTime(2026, 11, 27, 10, 0);

  const increaseSuggestion = LoadSuggestion(
    suggestIncrease: true,
    recommendation: 'Boa consistência nas séries. Aumente 2,5 kg na próxima.',
    nextWeightKg: 62.5,
    nextReps: 10,
  );

  const maintainSuggestion = LoadSuggestion(
    suggestIncrease: false,
    recommendation: 'Mantenha a carga atual até completar todas as repetições.',
    nextWeightKg: 60.0,
    nextReps: 10,
  );

  Widget buildApp({
    required _FakeLoadSuggestionRepository repo,
    ThemeData? theme,
    String exerciseId = 'bench',
  }) {
    return ProviderScope(
      overrides: [loadSuggestionRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: theme ?? AppTheme.light,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: LoadSuggestionBadge(userId: 'u1', exerciseId: exerciseId),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'não chama a IA ao montar, reconstruir ou rolar a lista — só ao tocar no botão',
    (tester) async {
      final repo = _FakeLoadSuggestionRepository(
        ({required userId, required exerciseId}) async => LoadSuggestionResult(
          suggestion: increaseSuggestion,
          fetchedAt: fetchedAt,
          nextAvailableAt: nextAvailableAt,
        ),
      );

      final rebuildNotifier = ValueNotifier<int>(0);
      addTearDown(rebuildNotifier.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [loadSuggestionRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ValueListenableBuilder<int>(
                valueListenable: rebuildNotifier,
                builder: (_, tick, _) => ListView.builder(
                  itemCount: 20,
                  itemBuilder: (_, index) => Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Exercício $index ($tick)'),
                        LoadSuggestionBadge(
                          userId: 'u1',
                          exerciseId: 'ex-$index',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Reconstruir o widget pai e rolar a lista não disparam chamadas.
      rebuildNotifier.value++;
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await tester.pumpAndSettle();

      expect(repo.callCount, 0);
      expect(
        find.byKey(const ValueKey('ai-suggestion-btn-ex-0')),
        findsOneWidget,
      );

      // Só chama quando o usuário toca no botão.
      await tester.tap(find.byKey(const ValueKey('ai-suggestion-btn-ex-0')));
      await tester.pumpAndSettle();

      expect(repo.callCount, 1);
      expect(find.text('Pode aumentar a carga!'), findsOneWidget);
      expect(find.textContaining('62,5 kg'), findsOneWidget);
    },
  );

  testWidgets('mostra carregando e depois sugestão salva com datas', (
    tester,
  ) async {
    final completer = Completer<LoadSuggestionResult>();
    final repo = _FakeLoadSuggestionRepository(
      ({required userId, required exerciseId}) => completer.future,
    );

    await tester.pumpWidget(buildApp(repo: repo));
    await tester.tap(find.text('Sugestão da IA'));
    await tester.pump();

    expect(find.text('Calculando sugestão de carga…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    completer.complete(
      LoadSuggestionResult(
        suggestion: maintainSuggestion,
        fetchedAt: fetchedAt,
        nextAvailableAt: nextAvailableAt,
        fromCache: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mantenha a carga'), findsOneWidget);
    expect(find.textContaining('Salva em 20/11/2026'), findsOneWidget);
    expect(
      find.textContaining('Nova disponível em 27/11/2026'),
      findsOneWidget,
    );
  });

  testWidgets(
    '404 (sem histórico) exibe orientação em pt-BR e permite tentar de novo',
    (tester) async {
      var attempt = 0;
      final repo = _FakeLoadSuggestionRepository(({
        required userId,
        required exerciseId,
      }) async {
        attempt++;
        if (attempt == 1) {
          throw const LoadSuggestionException(
            LoadSuggestionErrorKind.noHistory,
          );
        }
        return LoadSuggestionResult(
          suggestion: increaseSuggestion,
          fetchedAt: fetchedAt,
          nextAvailableAt: nextAvailableAt,
        );
      });

      await tester.pumpWidget(buildApp(repo: repo));
      await tester.tap(find.text('Sugestão da IA'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Conclua séries ou um treino'),
        findsOneWidget,
      );
      expect(find.text('Tentar de novo'), findsOneWidget);

      await tester.tap(find.text('Tentar de novo'));
      await tester.pumpAndSettle();

      expect(repo.callCount, 2);
      expect(find.text('Pode aumentar a carga!'), findsOneWidget);
    },
  );

  testWidgets('sem internet exibe mensagem distinta e botão Tentar de novo', (
    tester,
  ) async {
    final repo = _FakeLoadSuggestionRepository(
      ({required userId, required exerciseId}) async =>
          throw const LoadSuggestionException(LoadSuggestionErrorKind.offline),
    );

    await tester.pumpWidget(buildApp(repo: repo));
    await tester.tap(find.text('Sugestão da IA'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Sem conexão com a internet'), findsOneWidget);
    expect(find.text('Tentar de novo'), findsOneWidget);
  });

  testWidgets('429 sem cache exibe data do limite sem botão Tentar de novo', (
    tester,
  ) async {
    final repo = _FakeLoadSuggestionRepository(
      ({required userId, required exerciseId}) async =>
          throw LoadSuggestionException(
            LoadSuggestionErrorKind.rateLimited,
            nextAvailableAt: nextAvailableAt,
          ),
    );

    await tester.pumpWidget(buildApp(repo: repo));
    await tester.tap(find.text('Sugestão da IA'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Limite semanal atingido'), findsOneWidget);
    expect(find.textContaining('27/11/2026'), findsOneWidget);
    expect(find.text('Tentar de novo'), findsNothing);
  });

  testWidgets(
    'IA indisponível exibe mensagem amigável sem vazar texto bruto de exceção',
    (tester) async {
      final repo = _FakeLoadSuggestionRepository(
        ({required userId, required exerciseId}) async =>
            throw Exception('FunctionException(status: 503, raw secret trace)'),
      );

      await tester.pumpWidget(buildApp(repo: repo));
      await tester.tap(find.text('Sugestão da IA'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Sugestão da IA indisponível no momento'),
        findsOneWidget,
      );
      expect(find.textContaining('FunctionException'), findsNothing);
      expect(find.textContaining('secret trace'), findsNothing);
      expect(find.text('Tentar de novo'), findsOneWidget);
    },
  );

  testWidgets(
    'layout sem overflow em tela estreita (320px) nos temas claro e escuro',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final repo = _FakeLoadSuggestionRepository(
          ({required userId, required exerciseId}) async =>
              LoadSuggestionResult(
                suggestion: increaseSuggestion,
                fetchedAt: fetchedAt,
                nextAvailableAt: nextAvailableAt,
                fromCache: true,
              ),
        );

        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey(theme.brightness),
            child: buildApp(repo: repo, theme: theme),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sugestão da IA'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Pode aumentar a carga!'), findsOneWidget);
      }
    },
  );
}
