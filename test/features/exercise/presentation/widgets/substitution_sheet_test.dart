import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:olimpus/features/exercise/domain/repositories/i_substitute_repository.dart';
import 'package:olimpus/features/exercise/presentation/providers/substitution_provider.dart';
import 'package:olimpus/features/exercise/presentation/widgets/substitution_sheet.dart';

class _MockSubstituteRepository extends Mock implements ISubstituteRepository {}

void main() {
  late _MockSubstituteRepository mockRepo;

  setUp(() {
    mockRepo = _MockSubstituteRepository();
  });

  Widget buildTestWidget({
    required Widget child,
    required _MockSubstituteRepository repo,
  }) {
    return ProviderScope(
      overrides: [substituteRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(home: Scaffold(body: child)),
    );
  }

  testWidgets(
    'botão "Pedir sugestões à IA" traz sugestões com reason e badge IA, mantendo o catálogo visível',
    (tester) async {
      when(
        () => mockRepo.getSubstitutes(
          exerciseId: 'ex-1',
          userId: any(named: 'userId'),
        ),
      ).thenAnswer(
        (_) async => const [
          SubstituteSuggestion(
            id: 'catalog-1',
            name: 'Supino Inclinado com Halteres',
            equipment: 'dumbbell',
            imageUrl: null,
          ),
        ],
      );

      when(
        () => mockRepo.getCachedAiSubstitutes(
          exerciseId: any(named: 'exerciseId'),
          userId: any(named: 'userId'),
        ),
      ).thenReturn(null);

      final completer = Completer<List<SubstituteSuggestion>>();
      when(
        () => mockRepo.getAiSubstitutes(
          exerciseId: 'ex-1',
          userId: any(named: 'userId'),
        ),
      ).thenAnswer((_) => completer.future);

      await tester.pumpWidget(
        buildTestWidget(
          repo: mockRepo,
          child: Builder(
            builder: (context) => Consumer(
              builder: (context, ref, _) => ElevatedButton(
                onPressed: () =>
                    showExerciseSubstitutionSheet(context, ref, 'ex-1'),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();

      // Verifica que o catálogo está visível e o botão da IA aparece
      expect(find.text('Supino Inclinado com Halteres'), findsOneWidget);
      expect(find.text('Pedir sugestões à IA'), findsOneWidget);

      // Clica em "Pedir sugestões à IA"
      await tester.tap(find.text('Pedir sugestões à IA'));
      await tester.pump(); // Renderiza estado de loading

      expect(find.text('Consultando sugestões da IA...'), findsOneWidget);
      // Catálogo continua visível durante o carregamento da IA!
      expect(find.text('Supino Inclinado com Halteres'), findsOneWidget);

      // Completa a chamada da IA
      completer.complete(const [
        SubstituteSuggestion(
          id: 'ai-1',
          name: 'Flexão Declinada',
          equipment: 'body only',
          reason: 'Ativa porção clavicular do peitoral.',
          imageUrl: null,
          isAi: true,
        ),
      ]);
      await tester.pumpAndSettle(); // Conclui requisição da IA

      // Resultados da IA aparecem com reason e badge IA
      expect(find.text('Sugestões da IA'), findsOneWidget);
      expect(find.text('Flexão Declinada'), findsOneWidget);
      expect(find.text('Ativa porção clavicular do peitoral.'), findsOneWidget);
      expect(find.text('IA'), findsOneWidget);

      // O catálogo continua visível junto com as sugestões da IA!
      expect(find.text('Supino Inclinado com Halteres'), findsOneWidget);
      verify(() => mockRepo.getAiSubstitutes(exerciseId: 'ex-1')).called(1);
    },
  );

  testWidgets(
    'quando a IA falha, o catálogo continua visível e exibe mensagem amigável em pt-BR',
    (tester) async {
      when(
        () => mockRepo.getSubstitutes(
          exerciseId: 'ex-1',
          userId: any(named: 'userId'),
        ),
      ).thenAnswer(
        (_) async => const [
          SubstituteSuggestion(
            id: 'catalog-1',
            name: 'Crucifixo Reto',
            equipment: 'dumbbell',
            imageUrl: null,
          ),
        ],
      );

      when(
        () => mockRepo.getCachedAiSubstitutes(
          exerciseId: any(named: 'exerciseId'),
          userId: any(named: 'userId'),
        ),
      ).thenReturn(null);

      when(
        () => mockRepo.getAiSubstitutes(
          exerciseId: 'ex-1',
          userId: any(named: 'userId'),
        ),
      ).thenThrow(
        SubstituteException(
          SubstituteErrorKind.rateLimited,
          nextAvailableAt: DateTime.utc(2026, 12, 5, 14, 30),
        ),
      );

      await tester.pumpWidget(
        buildTestWidget(
          repo: mockRepo,
          child: Builder(
            builder: (context) => Consumer(
              builder: (context, ref, _) => ElevatedButton(
                onPressed: () =>
                    showExerciseSubstitutionSheet(context, ref, 'ex-1'),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pedir sugestões à IA'));
      await tester.pumpAndSettle();

      // Catálogo continua visível
      expect(find.text('Crucifixo Reto'), findsOneWidget);

      // Erro amigável com data formatada é exibido
      expect(find.textContaining('Limite semanal atingido'), findsOneWidget);
      expect(find.textContaining('Tentar novamente'), findsOneWidget);
    },
  );

  testWidgets(
    'sugestão da IA sem correspondência no catálogo (matched_id vazio) não é selecionável',
    (tester) async {
      when(
        () => mockRepo.getSubstitutes(
          exerciseId: 'ex-1',
          userId: any(named: 'userId'),
        ),
      ).thenAnswer(
        (_) async => const [
          SubstituteSuggestion(
            id: '', // sem match no catálogo
            name: 'Exercício Raro Exótico',
            equipment: 'outros',
            reason: 'Alternativa não cadastrada',
            imageUrl: null,
            isAi: true,
          ),
        ],
      );

      when(
        () => mockRepo.getCachedAiSubstitutes(
          exerciseId: any(named: 'exerciseId'),
          userId: any(named: 'userId'),
        ),
      ).thenReturn(null);

      await tester.pumpWidget(
        buildTestWidget(
          repo: mockRepo,
          child: Builder(
            builder: (context) => Consumer(
              builder: (context, ref, _) => ElevatedButton(
                onPressed: () =>
                    showExerciseSubstitutionSheet(context, ref, 'ex-1'),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();

      // Não deve exibir a indicação "(fora do catálogo)"
      expect(find.textContaining('(fora do catálogo)'), findsNothing);
      expect(find.text('Exercício Raro Exótico'), findsOneWidget);

      // Tenta clicar: a tela não deve fechar
      await tester.tap(find.text('Exercício Raro Exótico'));
      await tester.pumpAndSettle();

      // Permanece aberto porque o item não é selecionável
      expect(find.text('Substituir exercício'), findsOneWidget);
    },
  );

  testWidgets('resultado vazio da IA exibe mensagem clara em pt-BR', (
    tester,
  ) async {
    when(
      () => mockRepo.getSubstitutes(
        exerciseId: 'ex-1',
        userId: any(named: 'userId'),
      ),
    ).thenAnswer((_) async => const []);

    when(
      () => mockRepo.getCachedAiSubstitutes(
        exerciseId: any(named: 'exerciseId'),
        userId: any(named: 'userId'),
      ),
    ).thenReturn(null);

    when(
      () => mockRepo.getAiSubstitutes(
        exerciseId: 'ex-1',
        userId: any(named: 'userId'),
      ),
    ).thenAnswer((_) async => const []);

    await tester.pumpWidget(
      buildTestWidget(
        repo: mockRepo,
        child: Builder(
          builder: (context) => Consumer(
            builder: (context, ref, _) => ElevatedButton(
              onPressed: () =>
                  showExerciseSubstitutionSheet(context, ref, 'ex-1'),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Pedir sugestões à IA'), findsOneWidget);

    await tester.tap(find.text('Pedir sugestões à IA'));
    await tester.pumpAndSettle();

    expect(
      find.text('Nenhuma sugestão encontrada no catálogo para este exercício.'),
      findsOneWidget,
    );
  });

  testWidgets('erro anterior da IA não persiste ao reabrir o painel (Item 5)', (
    tester,
  ) async {
    when(
      () => mockRepo.getSubstitutes(
        exerciseId: 'ex-1',
        userId: any(named: 'userId'),
      ),
    ).thenAnswer(
      (_) async => const [
        SubstituteSuggestion(
          id: 'catalog-1',
          name: 'Supino Halteres',
          equipment: 'dumbbell',
          imageUrl: null,
        ),
      ],
    );

    when(
      () => mockRepo.getCachedAiSubstitutes(
        exerciseId: any(named: 'exerciseId'),
        userId: any(named: 'userId'),
      ),
    ).thenReturn(null);

    // Simula falha da IA na primeira tentativa
    when(
      () => mockRepo.getAiSubstitutes(
        exerciseId: 'ex-1',
        userId: any(named: 'userId'),
      ),
    ).thenThrow(const SubstituteException(SubstituteErrorKind.unavailable));

    await tester.pumpWidget(
      buildTestWidget(
        repo: mockRepo,
        child: Builder(
          builder: (context) => Consumer(
            builder: (context, ref, _) => ElevatedButton(
              onPressed: () =>
                  showExerciseSubstitutionSheet(context, ref, 'ex-1'),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    // 1. Abre o sheet
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Pedir sugestões à IA'), findsOneWidget);

    // 2. Clica em "Pedir sugestões à IA", que falha
    await tester.tap(find.text('Pedir sugestões à IA'));
    await tester.pumpAndSettle();

    // Erro exibido na tela
    expect(
      find.text(
        'Assistente de IA temporariamente indisponível. Tente novamente mais tarde.',
      ),
      findsOneWidget,
    );

    // 3. Fecha o painel tocando no botão Fechar
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();

    // Painel está fechado
    expect(find.text('Substituir exercício'), findsNothing);

    // 4. Reabre o painel para o mesmo exercício
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    // 5. O erro anterior da IA NÃO DEVE persistir! O botão da IA volta limpo
    expect(
      find.text(
        'Assistente de IA temporariamente indisponível. Tente novamente mais tarde.',
      ),
      findsNothing,
    );
    expect(find.text('Pedir sugestões à IA'), findsOneWidget);
  });
}
