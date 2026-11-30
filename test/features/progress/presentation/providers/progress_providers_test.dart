import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/features/auth/domain/entities/app_user.dart';
import 'package:olimpus/features/auth/presentation/providers/auth_providers.dart';
import 'package:olimpus/features/progress/domain/entities/exercise_progress_item.dart';
import 'package:olimpus/features/progress/domain/entities/workout_progress_template.dart';
import 'package:olimpus/features/progress/presentation/providers/progress_providers.dart';

void main() {
  const testUser = AppUser(
    id: 'user-test-123',
    email: 'atleta@olimpus.app',
    emailConfirmedAt: null,
  );

  group(
    'effectiveMuscleGroupFilterProvider & filteredExercisesProgressProvider',
    () {
      test('volta efetivamente para Todos quando o grupo muscular selecionado deixar de existir sem passar por select()', () async {
        final exercisesController =
            StreamController<List<ExerciseProgressItem>>.broadcast();

        final container = ProviderContainer(
          overrides: [
            currentUserProvider.overrideWithValue(testUser),
            exercisesProgressForSelectedWorkoutProvider.overrideWith(
              (ref) => exercisesController.stream,
            ),
          ],
        );

        addTearDown(() {
          container.dispose();
          exercisesController.close();
        });

        // 1. Emite exercícios com Peito e Tríceps
        final initialExercises = [
          ExerciseProgressItem(
            exerciseId: 'ex-bench',
            name: 'Supino Reto',
            primaryMuscles: const ['chest'],
            lastWeightKg: 80.0,
            previousWeightKg: 75.0,
            variation: WeightVariationType.up,
            lastSessionDate: DateTime(2026, 10, 1),
          ),
          ExerciseProgressItem(
            exerciseId: 'ex-triceps',
            name: 'Tríceps Corda',
            primaryMuscles: const ['triceps'],
            lastWeightKg: 30.0,
            previousWeightKg: 30.0,
            variation: WeightVariationType.stable,
            lastSessionDate: DateTime(2026, 10, 1),
          ),
        ];

        // Mantém os providers ativos para escutar os streams
        container.listen(
          exercisesProgressForSelectedWorkoutProvider,
          (_, _) {},
        );
        container.listen(availableMuscleGroupsForWorkoutProvider, (_, _) {});
        container.listen(filteredExercisesProgressProvider, (_, _) {});

        exercisesController.add(initialExercises);
        await pumpEventQueue();

        expect(
          container.read(availableMuscleGroupsForWorkoutProvider),
          containsAll(['Peito', 'Tríceps']),
        );

        // Usuário seleciona o grupo "Peito"
        container
            .read(selectedMuscleGroupFilterProvider.notifier)
            .select('Peito');

        expect(container.read(selectedMuscleGroupFilterProvider), 'Peito');
        expect(container.read(effectiveMuscleGroupFilterProvider), 'Peito');

        var filtered =
            container.read(filteredExercisesProgressProvider).value ?? [];
        expect(filtered.length, 1);
        expect(filtered.first.name, 'Supino Reto');

        // 2. A lista de exercícios muda reativamente (ex.: fallback ao excluir ficha)
        // para conter apenas exercícios de Pernas/Quadríceps, SEM chamar select() no filtro de músculo.
        final updatedExercises = [
          ExerciseProgressItem(
            exerciseId: 'ex-squat',
            name: 'Agachamento Livre',
            primaryMuscles: const ['quadriceps'],
            lastWeightKg: 100.0,
            previousWeightKg: 95.0,
            variation: WeightVariationType.up,
            lastSessionDate: DateTime(2026, 10, 2),
          ),
          ExerciseProgressItem(
            exerciseId: 'ex-leg-press',
            name: 'Leg Press',
            primaryMuscles: const ['quadriceps'],
            lastWeightKg: 200.0,
            previousWeightKg: null,
            variation: WeightVariationType.none,
            lastSessionDate: DateTime(2026, 10, 2),
          ),
        ];

        exercisesController.add(updatedExercises);
        await pumpEventQueue();

        // Grupos disponíveis agora contêm apenas Pernas
        expect(container.read(availableMuscleGroupsForWorkoutProvider), [
          'Pernas',
        ]);

        // Embora o state do notifier ainda guarde o histórico "Peito",
        // o filtro EFETIVO deve voltar para null ("Todos")
        expect(container.read(effectiveMuscleGroupFilterProvider), isNull);

        // E a lista final filtrada NÃO fica vazia: exibe todos os exercícios da nova lista!
        filtered =
            container.read(filteredExercisesProgressProvider).value ?? [];
        expect(filtered.length, 2);
        expect(filtered.map((e) => e.name), ['Agachamento Livre', 'Leg Press']);
      });

      test('SelectedWorkoutFilterNotifier faz fallback quando a ficha selecionada deixa de existir', () async {
        final templatesController =
            StreamController<List<WorkoutProgressTemplate>>.broadcast();

        final container = ProviderContainer(
          overrides: [
            currentUserProvider.overrideWithValue(testUser),
            templatesWithCompletedSessionsProvider.overrideWith(
              (ref) => templatesController.stream,
            ),
          ],
        );

        addTearDown(() {
          container.dispose();
          templatesController.close();
        });

        container.listen(selectedWorkoutFilterProvider, (_, _) {});

        final templatesInitial = [
          WorkoutProgressTemplate(
            id: 'template-1',
            name: 'Treino A',
            lastSessionDate: DateTime(2026, 10, 10),
          ),
          WorkoutProgressTemplate(
            id: 'template-2',
            name: 'Treino B',
            lastSessionDate: DateTime(2026, 10, 5),
          ),
        ];

        templatesController.add(templatesInitial);
        await pumpEventQueue();

        // Inicialmente seleciona a mais recente por padrão
        expect(container.read(selectedWorkoutFilterProvider), 'template-1');

        // Usuário escolhe template-2
        container
            .read(selectedWorkoutFilterProvider.notifier)
            .select('template-2');
        expect(container.read(selectedWorkoutFilterProvider), 'template-2');

        // Template-2 é excluído e o stream emite apenas template-1
        templatesController.add([templatesInitial.first]);
        await pumpEventQueue();

        // Faz fallback para template-1
        expect(container.read(selectedWorkoutFilterProvider), 'template-1');

        // Todas as fichas são excluídas
        templatesController.add([]);
        await pumpEventQueue();

        // Faz fallback para null ("Todos")
        expect(container.read(selectedWorkoutFilterProvider), isNull);
      });
    },
  );
}
