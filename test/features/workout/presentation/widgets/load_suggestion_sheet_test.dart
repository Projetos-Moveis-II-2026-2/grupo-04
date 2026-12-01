import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/core/theme/app_theme.dart';
import 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart';
import 'package:olimpus/features/workout/domain/repositories/i_load_suggestion_repository.dart';
import 'package:olimpus/features/workout/presentation/providers/suggestion_provider.dart';
import 'package:olimpus/features/workout/presentation/widgets/load_suggestion_sheet.dart';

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
    bool canApply = true,
    ValueChanged<LoadSuggestion?>? onClosed,
  }) {
    return ProviderScope(
      overrides: [loadSuggestionRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: theme ?? AppTheme.light,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () async {
                final applied = await showLoadSuggestionSheet(
                  context,
                  ref,
                  suggestionKey: (userId: 'u1', exerciseId: 'bench'),
                  exerciseName: 'Supino reto',
                  canApply: canApply,
                );
                onClosed?.call(applied);
              },
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
  }

  _FakeLoadSuggestionRepository repoWith(LoadSuggestion suggestion) =>
      _FakeLoadSuggestionRepository(
        ({required userId, required exerciseId}) async => LoadSuggestionResult(
          suggestion: suggestion,
          fetchedAt: fetchedAt,
          nextAvailableAt: nextAvailableAt,
        ),
      );

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'abrir chama a IA uma única vez; reabrir mostra o resultado já carregado',
    (tester) async {
      final repo = repoWith(increaseSuggestion);
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();
      expect(repo.callCount, 0);

      await open(tester);
      expect(repo.callCount, 1);
      expect(find.text('Supino reto'), findsOneWidget);
      expect(find.text('Pode aumentar a carga'), findsOneWidget);
      expect(find.text('62,5 kg × 10'), findsOneWidget);
      expect(find.text(increaseSuggestion.recommendation), findsOneWidget);
      expect(find.text('Nova sugestão em 27/11'), findsOneWidget);
      expect(find.textContaining('20/11'), findsNothing);

      await close(tester);
      expect(find.text('Pode aumentar a carga'), findsNothing);
      await open(tester);

      expect(repo.callCount, 1);
      expect(find.text('Pode aumentar a carga'), findsOneWidget);
    },
  );

  testWidgets('"Aplicar nas séries" fecha o painel e devolve a sugestão', (
    tester,
  ) async {
    LoadSuggestion? applied;
    await tester.pumpWidget(
      buildApp(
        repo: repoWith(increaseSuggestion),
        onClosed: (s) => applied = s,
      ),
    );
    await open(tester);

    await tester.tap(find.text('Aplicar nas séries'));
    await tester.pumpAndSettle();

    expect(applied, increaseSuggestion);
    expect(find.text('Pode aumentar a carga'), findsNothing);
  });

  testWidgets('sem canApply o botão de aplicar não aparece', (tester) async {
    await tester.pumpWidget(
      buildApp(repo: repoWith(increaseSuggestion), canApply: false),
    );
    await open(tester);

    expect(find.text('62,5 kg × 10'), findsOneWidget);
    expect(find.text('Aplicar nas séries'), findsNothing);
  });

  testWidgets('sem carga nem reps sugeridas não há destaque nem botão', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildApp(
        repo: repoWith(
          const LoadSuggestion(
            suggestIncrease: false,
            recommendation: 'Foque na execução.',
            nextWeightKg: null,
            nextReps: null,
          ),
        ),
      ),
    );
    await open(tester);

    expect(find.text('Foque na execução.'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-suggestion-values')), findsNothing);
    expect(find.text('Aplicar nas séries'), findsNothing);
  });

  for (final (weight, reps, label) in [
    (61.25, null, '61,25 kg'),
    (null, 8, '8 reps'),
  ]) {
    testWidgets('com um único valor sugerido destaca "$label"', (tester) async {
      await tester.pumpWidget(
        buildApp(
          repo: repoWith(
            LoadSuggestion(
              suggestIncrease: true,
              recommendation: '',
              nextWeightKg: weight,
              nextReps: reps,
            ),
          ),
        ),
      );
      await open(tester);

      expect(find.text(label), findsOneWidget);
      expect(find.text('Aplicar nas séries'), findsOneWidget);
    });
  }

  testWidgets('mostra carregando e depois a sugestão com uma única data', (
    tester,
  ) async {
    final completer = Completer<LoadSuggestionResult>();
    final repo = _FakeLoadSuggestionRepository(
      ({required userId, required exerciseId}) => completer.future,
    );

    await tester.pumpWidget(buildApp(repo: repo));
    await tester.tap(find.text('abrir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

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
    expect(find.text('Nova sugestão em 27/11'), findsOneWidget);
    expect(find.textContaining('20/11'), findsNothing);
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
      await open(tester);

      expect(
        find.textContaining('Conclua séries ou um treino'),
        findsOneWidget,
      );
      expect(find.text('Tentar de novo'), findsOneWidget);

      await tester.tap(find.text('Tentar de novo'));
      await tester.pumpAndSettle();

      expect(repo.callCount, 2);
      expect(find.text('Pode aumentar a carga'), findsOneWidget);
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
    await open(tester);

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
    await open(tester);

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
      await open(tester);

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
        await open(tester);

        expect(tester.takeException(), isNull);
        expect(find.text('Pode aumentar a carga'), findsOneWidget);
      }
    },
  );
}
