import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:olimpus/features/exercise/data/datasources/substitute_datasource.dart';
import 'package:olimpus/features/exercise/domain/repositories/i_substitute_repository.dart';
import 'package:olimpus/features/exercise/presentation/providers/substitution_provider.dart';
import 'package:olimpus/features/workout/domain/entities/catalog_exercise.dart';
import 'package:olimpus/features/workout/domain/entities/template_exercise_item.dart';
import 'package:olimpus/features/workout/domain/entities/workout_template_entity.dart';
import 'package:olimpus/features/workout/domain/repositories/i_workout_template_repository.dart';
import 'package:olimpus/features/workout/presentation/pages/template_form_page.dart';
import 'package:olimpus/features/workout/presentation/providers/workout_template_providers.dart';

class _FakeWorkoutTemplateRepository implements IWorkoutTemplateRepository {
  final List<WorkoutTemplateEntity> templates = <WorkoutTemplateEntity>[];

  @override
  Stream<List<WorkoutTemplateEntity>> watchTemplates(String userId) async* {
    yield List<WorkoutTemplateEntity>.from(templates);
  }

  @override
  Future<WorkoutTemplateEntity?> getTemplateById(String templateId) async {
    for (final t in templates) {
      if (t.id == templateId) return t;
    }
    return null;
  }

  @override
  Future<void> saveTemplate(WorkoutTemplateEntity template) async {
    final idx = templates.indexWhere((t) => t.id == template.id);
    if (idx >= 0) {
      templates[idx] = template;
    } else {
      templates.add(template);
    }
  }

  @override
  Future<void> deleteTemplate(String templateId) async {
    templates.removeWhere((t) => t.id == templateId);
  }

  @override
  Stream<List<CatalogExercise>> watchCatalogExercises() =>
      Stream.value(const <CatalogExercise>[]);

  @override
  Future<void> ensureCatalogSynced() async {}
}

class _MockSubstituteRepository extends Mock implements ISubstituteRepository {}

void main() {
  late _FakeWorkoutTemplateRepository fakeTemplateRepo;
  late _MockSubstituteRepository mockSubstituteRepo;

  setUp(() {
    fakeTemplateRepo = _FakeWorkoutTemplateRepository();
    mockSubstituteRepo = _MockSubstituteRepository();
  });

  testWidgets(
    'TemplateFormPage substitui exercício mantendo posição, séries e reps alvo, e bloqueia duplicados',
    (tester) async {
      final initialTemplate = WorkoutTemplateEntity(
        id: 'tpl-100',
        userId: 'user-1',
        name: 'Treino Hipertrofia',
        exercises: const [
          TemplateExerciseItem(
            id: 'item-1',
            templateId: 'tpl-100',
            exerciseId: 'ex-squat',
            exerciseName: 'Agachamento Livre',
            sortOrder: 0,
            targetSets: 4,
            targetReps: 8,
          ),
          TemplateExerciseItem(
            id: 'item-2',
            templateId: 'tpl-100',
            exerciseId: 'ex-bench',
            exerciseName: 'Supino Reto Barra',
            sortOrder: 1,
            targetSets: 3,
            targetReps: 12,
          ),
        ],
        synced: true,
        updatedAt: DateTime(2026, 11, 1),
      );

      when(
        () => mockSubstituteRepo.getSubstitutes(
          exerciseId: 'ex-bench',
          userId: any(named: 'userId'),
        ),
      ).thenAnswer(
        (_) async => const [
          SubstituteSuggestion(
            id: 'ex-dumbbell-bench',
            externalId: 'Dumbbell_Bench_Press',
            name: 'Supino Reto com Halteres',
            equipment: 'dumbbell',
            imageUrl: null,
          ),
          SubstituteSuggestion(
            id: 'ex-squat', // Já existente na ficha!
            name: 'Agachamento Livre',
            equipment: 'barbell',
            imageUrl: null,
          ),
        ],
      );

      when(() => mockSubstituteRepo.getCatalogSubstitutes('ex-bench'))
          .thenAnswer(
            (_) async => const [
              SubstituteSuggestion(
                id: 'ex-dumbbell-bench',
                externalId: 'Dumbbell_Bench_Press',
                name: 'Supino Reto com Halteres',
                equipment: 'dumbbell',
                imageUrl: null,
              ),
              SubstituteSuggestion(
                id: 'ex-squat', // Já existente na ficha!
                name: 'Agachamento Livre',
                equipment: 'barbell',
                imageUrl: null,
              ),
            ],
          );

      when(
        () => mockSubstituteRepo.resolveCatalogExercise(
          'ex-dumbbell-bench',
          fallbackName: any(named: 'fallbackName'),
          fallbackImageUrl: any(named: 'fallbackImageUrl'),
          fallbackEquipment: any(named: 'fallbackEquipment'),
        ),
      ).thenAnswer(
        (_) async => const SubstituteSuggestion(
          id: 'ex-dumbbell-bench',
          externalId: 'Dumbbell_Bench_Press',
          name: 'Supino Reto com Halteres',
          equipment: 'dumbbell',
          imageUrl: null,
        ),
      );

      when(
        () => mockSubstituteRepo.getCachedAiSubstitutes(
          exerciseId: any(named: 'exerciseId'),
          userId: any(named: 'userId'),
        ),
      ).thenReturn(null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutTemplateRepositoryProvider.overrideWithValue(
              fakeTemplateRepo,
            ),
            substituteRepositoryProvider.overrideWithValue(mockSubstituteRepo),
          ],
          child: MaterialApp(
            home: TemplateFormPage(initialTemplate: initialTemplate),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verifica exibição inicial dos dois itens
      expect(find.text('Agachamento Livre'), findsOneWidget);
      expect(find.text('Supino Reto Barra'), findsOneWidget);

      // Clica no botão "Substituir exercício" do segundo item (Supino Reto Barra)
      final substituteButtons = find.byTooltip('Substituir exercício');
      expect(substituteButtons, findsNWidgets(2));
      await tester.tap(substituteButtons.at(1));
      await tester.pumpAndSettle();

      // BottomSheet aberto: deve listar as substituições
      expect(find.text('Substituir exercício'), findsOneWidget);
      expect(find.text('Supino Reto com Halteres'), findsOneWidget);

      // 1. Teste de bloqueio de duplicado:
      // O exercício "Agachamento Livre" já existe na ficha -> exibe "Já adicionado"
      expect(find.text('Já adicionado'), findsOneWidget);

      // Tenta clicar no exercício duplicado
      await tester.tap(find.text('Agachamento Livre').last);
      await tester.pumpAndSettle();

      // Sheet NÃO deve fechar para item duplicado
      expect(find.text('Substituir exercício'), findsOneWidget);

      // 2. Agora seleciona o exercício válido "Supino Reto com Halteres"
      await tester.tap(find.text('Supino Reto com Halteres'));
      await tester.pumpAndSettle();

      // Sheet fechou e o segundo item agora é "Supino Reto com Halteres"
      expect(find.text('Supino Reto Barra'), findsNothing);
      expect(find.text('Supino Reto com Halteres'), findsOneWidget);

      // Verifica se as séries e repetições alvo do segundo item foram PRESERVADAS (3 séries, 12 reps)
      expect(find.text('3'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);

      // Salva a ficha
      await tester.tap(find.text('Salvar alterações'));
      await tester.pumpAndSettle();

      // Verifica persistência no repositório com posição mantida
      expect(fakeTemplateRepo.templates, hasLength(1));
      final saved = fakeTemplateRepo.templates.single;
      expect(saved.exercises, hasLength(2));
      expect(saved.exercises[0].exerciseId, 'ex-squat');
      expect(saved.exercises[1].exerciseId, 'ex-dumbbell-bench');
      expect(saved.exercises[1].exerciseName, 'Supino Reto com Halteres');
      expect(saved.exercises[1].targetSets, 3);
      expect(saved.exercises[1].targetReps, 12);
      expect(saved.exercises[1].sortOrder, 1);
    },
  );
}
