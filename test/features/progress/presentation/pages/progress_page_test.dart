import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:olimpus/core/widgets/app_error_widget.dart';
import 'package:olimpus/features/auth/domain/entities/app_user.dart';
import 'package:olimpus/features/auth/presentation/providers/auth_providers.dart';
import 'package:olimpus/features/progress/domain/entities/exercise_progress_item.dart';
import 'package:olimpus/features/progress/domain/entities/monthly_workout_summary.dart';
import 'package:olimpus/features/progress/domain/entities/streak.dart';
import 'package:olimpus/features/progress/domain/entities/workout_progress_template.dart';
import 'package:olimpus/features/progress/domain/entities/workout_volume_point.dart';
import 'package:olimpus/features/progress/presentation/pages/progress_page.dart';
import 'package:olimpus/features/progress/presentation/providers/progress_providers.dart';
import 'package:olimpus/features/progress/presentation/widgets/exercise_progress_tile.dart';
import 'package:olimpus/features/progress/presentation/widgets/exercise_search_field.dart';
import 'package:olimpus/features/progress/presentation/widgets/muscle_filter_chips.dart';
import 'package:olimpus/features/progress/presentation/widgets/progress_skeletons.dart';
import 'package:olimpus/features/progress/presentation/widgets/workout_selector_bar.dart';
import 'package:olimpus/features/progress/presentation/widgets/workout_volume_chart.dart';

MonthlyWorkoutSummary _emptyMonth() {
  final now = DateTime.now();
  return MonthlyWorkoutSummary(
    month: DateTime(now.year, now.month),
    trainedDays: const {},
    workoutCount: 0,
    totalVolumeKg: 0,
  );
}

void main() {
  const testUser = AppUser(
    id: 'user-test-123',
    email: 'atleta@olimpus.app',
    emailConfirmedAt: null,
  );

  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
  });

  final calendarAndStreakOverrides = [
    currentUserProvider.overrideWithValue(testUser),
    monthlyWorkoutSummaryProvider.overrideWith(
      (ref) => Stream.value(_emptyMonth()),
    ),
    workoutStreakProvider.overrideWith(
      (ref) => Stream.value(const Streak(current: 0, best: 0)),
    ),
    waterStreakProvider.overrideWith(
      (ref) => Stream.value(const Streak(current: 0, best: 0)),
    ),
    hasDemoDataProgressionProvider.overrideWith((ref) => Stream.value(false)),
  ];

  final mockTemplates = [
    WorkoutProgressTemplate(
      id: 'template-a',
      name: 'Treino A - Peito',
      lastSessionDate: DateTime(2026, 10, 10, 10, 0),
    ),
    WorkoutProgressTemplate(
      id: 'template-b',
      name: 'Treino B - Pernas',
      lastSessionDate: DateTime(2026, 10, 5, 10, 0),
    ),
  ];

  final mockExercisesTemplateA = [
    ExerciseProgressItem(
      exerciseId: 'ex-bench',
      name: 'Supino Reto com Barra',
      primaryMuscles: const ['chest'],
      lastWeightKg: 80.0,
      previousWeightKg: 75.0,
      variation: WeightVariationType.up,
      lastSessionDate: DateTime(2026, 10, 10, 10, 0),
    ),
    ExerciseProgressItem(
      exerciseId: 'ex-incline-press',
      name: 'Supino Inclinado',
      primaryMuscles: const ['chest', 'shoulders'],
      lastWeightKg: 60.0,
      previousWeightKg: 65.0,
      variation: WeightVariationType.down,
      lastSessionDate: DateTime(2026, 10, 10, 10, 0),
    ),
    ExerciseProgressItem(
      exerciseId: 'ex-triceps',
      name: 'Tríceps Testa',
      primaryMuscles: const ['triceps'],
      lastWeightKg: 30.0,
      previousWeightKg: 30.0,
      variation: WeightVariationType.stable,
      lastSessionDate: DateTime(2026, 10, 10, 10, 0),
    ),
    ExerciseProgressItem(
      exerciseId: 'ex-custom',
      name: 'Exercício Desconhecido',
      primaryMuscles: const [],
      lastWeightKg: 20.0,
      previousWeightKg: null,
      variation: WeightVariationType.none,
      lastSessionDate: DateTime(2026, 10, 10, 10, 0),
    ),
  ];

  final mockVolumePoints = [
    WorkoutVolumePoint(
      sessionId: 'sess-1',
      date: DateTime(2026, 10, 1, 10, 0),
      volumeKg: 1000.0,
    ),
    WorkoutVolumePoint(
      sessionId: 'sess-2',
      date: DateTime(2026, 10, 10, 10, 0),
      volumeKg: 1250.0,
    ),
  ];

  group('ProgressPage Widget Tests', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      binding.platformDispatcher.views.first.physicalSize = const Size(
        800,
        2000,
      );
      binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
    });

    tearDown(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      binding.platformDispatcher.views.first.resetPhysicalSize();
      binding.platformDispatcher.views.first.resetDevicePixelRatio();
    });
    testWidgets(
      'exibe estado vazio quando usuário não possui treinos registrados',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ...calendarAndStreakOverrides,
              templatesWithCompletedSessionsProvider.overrideWith(
                (ref) => Stream.value(const []),
              ),
              exercisesProgressForSelectedWorkoutProvider.overrideWith(
                (ref) => Stream.value(const []),
              ),
            ],
            child: const MaterialApp(home: ProgressPage()),
          ),
        );

        await tester.pumpAndSettle();

        expect(find.text('Evolução'), findsOneWidget);
        expect(find.text('Treine para ver sua evolução'), findsOneWidget);
        expect(
          find.textContaining(
            'Complete séries nos seus treinos para acompanhar aqui a curva',
          ),
          findsOneWidget,
        );
        expect(find.text('Gerar dados de demonstração'), findsOneWidget);
        expect(find.text('Ver Consumo de Água'), findsOneWidget);
      },
    );

    testWidgets('exibe skeleton durante o carregamento inicial', (
      tester,
    ) async {
      final templatesCtrl = StreamController<List<WorkoutProgressTemplate>>();
      addTearDown(templatesCtrl.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...calendarAndStreakOverrides,
            templatesWithCompletedSessionsProvider.overrideWith(
              (ref) => templatesCtrl.stream,
            ),
            exercisesProgressForSelectedWorkoutProvider.overrideWith(
              (ref) => Stream.value(const []),
            ),
          ],
          child: const MaterialApp(home: ProgressPage()),
        ),
      );
      await tester.pump();

      expect(find.byType(ProgressPageSkeleton), findsOneWidget);
    });

    testWidgets('exibe AppErrorWidget em caso de falha no stream', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...calendarAndStreakOverrides,
            templatesWithCompletedSessionsProvider.overrideWith(
              (ref) => Stream.error(Exception('Erro de banco')),
            ),
            exercisesProgressForSelectedWorkoutProvider.overrideWith(
              (ref) => Stream.value(const []),
            ),
          ],
          child: const MaterialApp(home: ProgressPage()),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.byType(AppErrorWidget), findsOneWidget);
    });

    testWidgets(
      'exibe visão por treino com ficha selecionada, gráfico de volume, chips e lista de exercícios',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ...calendarAndStreakOverrides,
              templatesWithCompletedSessionsProvider.overrideWith(
                (ref) => Stream.value(mockTemplates),
              ),
              selectedTemplateVolumeProgressionProvider.overrideWith(
                (ref) => Stream.value(mockVolumePoints),
              ),
              exercisesProgressForSelectedWorkoutProvider.overrideWith(
                (ref) => Stream.value(mockExercisesTemplateA),
              ),
            ],
            child: const MaterialApp(home: ProgressPage()),
          ),
        );

        await tester.pumpAndSettle();

        // 1. Cabeçalho e Seletor
        expect(find.text('Evolução'), findsOneWidget);
        expect(find.text('Visão por treino'), findsOneWidget);
        expect(find.byType(WorkoutSelectorBar), findsOneWidget);
        expect(find.text('Treino A - Peito'), findsWidgets);
        expect(find.text('Treino B - Pernas'), findsOneWidget);
        expect(
          find.text('Todos'),
          findsWidgets,
        ); // No seletor e no chip de músculo

        // 2. Gráfico de Volume (exibido para ficha selecionada)
        expect(find.byType(WorkoutVolumeChart), findsOneWidget);
        expect(find.text('Volume por sessão'), findsOneWidget);

        // 3. Chips de músculo derivados de primary_muscles presentes
        expect(find.byType(MuscleFilterChips), findsOneWidget);
        expect(find.text('Peito'), findsOneWidget);
        expect(find.text('Tríceps'), findsOneWidget);
        expect(find.text('Ombros'), findsOneWidget);

        // 4. Lista de exercícios com carga e variação
        expect(find.byType(ExerciseProgressTile), findsNWidgets(4));
        expect(find.text('Supino Reto com Barra'), findsOneWidget);
        expect(find.text('Última carga: 80 kg'), findsOneWidget);
        expect(find.text('+5 kg'), findsOneWidget); // Alta

        expect(find.text('Supino Inclinado'), findsOneWidget);
        expect(find.text('Última carga: 60 kg'), findsOneWidget);
        expect(find.text('-5 kg'), findsOneWidget); // Queda

        expect(find.text('Tríceps Testa'), findsOneWidget);
        expect(find.text('Última carga: 30 kg'), findsOneWidget);
        expect(find.text('Estável'), findsOneWidget); // Estável

        expect(find.text('Exercício Desconhecido'), findsOneWidget);
      },
    );

    testWidgets(
      'filtrar por chip de músculo reduz a lista e mantém não reconhecido em Todos',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ...calendarAndStreakOverrides,
              templatesWithCompletedSessionsProvider.overrideWith(
                (ref) => Stream.value(mockTemplates),
              ),
              selectedTemplateVolumeProgressionProvider.overrideWith(
                (ref) => Stream.value(mockVolumePoints),
              ),
              exercisesProgressForSelectedWorkoutProvider.overrideWith(
                (ref) => Stream.value(mockExercisesTemplateA),
              ),
            ],
            child: const MaterialApp(home: ProgressPage()),
          ),
        );

        await tester.pumpAndSettle();

        // Inicialmente em "Todos" os músculos: 4 exercícios
        expect(find.byType(ExerciseProgressTile), findsNWidgets(4));
        expect(find.text('Exercício Desconhecido'), findsOneWidget);

        // Toca no chip "Tríceps"
        await tester.ensureVisible(
          find.byKey(const Key('muscle_chip_Tríceps')),
        );
        await tester.tap(find.byKey(const Key('muscle_chip_Tríceps')));
        await tester.pumpAndSettle();

        // Agora apenas Tríceps Testa deve aparecer
        expect(find.byType(ExerciseProgressTile), findsOneWidget);
        expect(find.text('Tríceps Testa'), findsOneWidget);
        expect(find.text('Supino Reto com Barra'), findsNothing);
        expect(find.text('Exercício Desconhecido'), findsNothing);

        // Volta para "Todos"
        await tester.ensureVisible(find.byKey(const Key('muscle_chip_all')));
        await tester.tap(find.byKey(const Key('muscle_chip_all')));
        await tester.pumpAndSettle();

        expect(find.byType(ExerciseProgressTile), findsNWidgets(4));
        expect(find.text('Exercício Desconhecido'), findsOneWidget);
      },
    );

    testWidgets(
      'selecionar "Todos" oculta gráfico de volume e exibe campo de busca por nome',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ...calendarAndStreakOverrides,
              templatesWithCompletedSessionsProvider.overrideWith(
                (ref) => Stream.value(mockTemplates),
              ),
              selectedTemplateVolumeProgressionProvider.overrideWith(
                (ref) => Stream.value(mockVolumePoints),
              ),
              exercisesProgressForSelectedWorkoutProvider.overrideWith(
                (ref) => Stream.value(mockExercisesTemplateA),
              ),
            ],
            child: const MaterialApp(home: ProgressPage()),
          ),
        );

        await tester.pumpAndSettle();

        // Inicialmente ficha selecionada: tem gráfico de volume, não tem busca
        expect(find.byType(WorkoutVolumeChart), findsOneWidget);
        expect(find.byType(ExerciseSearchField), findsNothing);

        // Seleciona o chip "Todos" no seletor de treinos
        await tester.ensureVisible(
          find.byKey(const Key('workout_filter_chip_all')),
        );
        await tester.tap(find.byKey(const Key('workout_filter_chip_all')));
        await tester.pumpAndSettle();

        // Em "Todos": sem gráfico de volume, com busca de texto
        expect(find.byType(WorkoutVolumeChart), findsNothing);
        expect(find.byType(ExerciseSearchField), findsOneWidget);

        // Digita na busca
        await tester.enterText(
          find.byKey(const Key('exercise_search_field')),
          'Inclinado',
        );
        await tester.pumpAndSettle();

        // Apenas Supino Inclinado deve aparecer
        expect(find.byType(ExerciseProgressTile), findsOneWidget);
        expect(find.text('Supino Inclinado'), findsOneWidget);
        expect(find.text('Supino Reto com Barra'), findsNothing);

        // Limpa a busca
        await tester.ensureVisible(
          find.byKey(const Key('exercise_search_clear_button')),
        );
        await tester.tap(find.byKey(const Key('exercise_search_clear_button')));
        await tester.pumpAndSettle();
        expect(find.byType(ExerciseProgressTile), findsNWidgets(4));
      },
    );

    testWidgets('ao trocar de ficha, o filtro de músculo reseta para "Todos"', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...calendarAndStreakOverrides,
            templatesWithCompletedSessionsProvider.overrideWith(
              (ref) => Stream.value(mockTemplates),
            ),
            selectedTemplateVolumeProgressionProvider.overrideWith(
              (ref) => Stream.value(mockVolumePoints),
            ),
            exercisesProgressForSelectedWorkoutProvider.overrideWith(
              (ref) => Stream.value(mockExercisesTemplateA),
            ),
          ],
          child: const MaterialApp(home: ProgressPage()),
        ),
      );

      await tester.pumpAndSettle();

      // Seleciona Tríceps
      await tester.ensureVisible(find.byKey(const Key('muscle_chip_Tríceps')));
      await tester.tap(find.byKey(const Key('muscle_chip_Tríceps')));
      await tester.pumpAndSettle();
      expect(find.byType(ExerciseProgressTile), findsOneWidget);

      // Troca para Treino B
      await tester.ensureVisible(
        find.byKey(const Key('workout_filter_chip_template-b')),
      );
      await tester.tap(find.byKey(const Key('workout_filter_chip_template-b')));
      await tester.pumpAndSettle();

      // O filtro de músculo deve ter voltado para Todos
      final context = tester.element(find.byType(ProgressPage));
      final container = ProviderScope.containerOf(context);
      expect(container.read(selectedMuscleGroupFilterProvider), isNull);
    });

    testWidgets(
      'toque no exercício dispara navegação para /progress/exercise/:id',
      (tester) async {
        String? navigatedRoute;

        final router = GoRouter(
          initialLocation: '/progress',
          routes: [
            GoRoute(
              path: '/progress',
              builder: (context, state) => const ProgressPage(),
              routes: [
                GoRoute(
                  path: 'exercise/:id',
                  builder: (context, state) {
                    navigatedRoute = state.uri.toString();
                    return Scaffold(
                      body: Text('Detalhe ${state.pathParameters['id']}'),
                    );
                  },
                ),
              ],
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ...calendarAndStreakOverrides,
              templatesWithCompletedSessionsProvider.overrideWith(
                (ref) => Stream.value(mockTemplates),
              ),
              selectedTemplateVolumeProgressionProvider.overrideWith(
                (ref) => Stream.value(mockVolumePoints),
              ),
              exercisesProgressForSelectedWorkoutProvider.overrideWith(
                (ref) => Stream.value(mockExercisesTemplateA),
              ),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );

        await tester.pumpAndSettle();

        // Clica no Supino Reto com Barra
        await tester.ensureVisible(
          find.byKey(const Key('exercise_progress_tile_ex-bench')),
        );
        await tester.tap(
          find.byKey(const Key('exercise_progress_tile_ex-bench')),
        );
        await tester.pumpAndSettle();

        expect(navigatedRoute, contains('/progress/exercise/ex-bench'));
        expect(find.text('Detalhe ex-bench'), findsOneWidget);
      },
    );

    testWidgets(
      'volta efetivamente o filtro e seleção para Todos quando o grupo muscular selecionado deixar de existir na lista',
      (tester) async {
        final exercisesController =
            StreamController<List<ExerciseProgressItem>>.broadcast();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ...calendarAndStreakOverrides,
              templatesWithCompletedSessionsProvider.overrideWith(
                (ref) => Stream.value(mockTemplates),
              ),
              selectedTemplateVolumeProgressionProvider.overrideWith(
                (ref) => Stream.value(mockVolumePoints),
              ),
              exercisesProgressForSelectedWorkoutProvider.overrideWith(
                (ref) => exercisesController.stream,
              ),
            ],
            child: const MaterialApp(home: ProgressPage()),
          ),
        );

        // 1. Emite exercícios com Peito e Tríceps
        exercisesController.add(mockExercisesTemplateA);
        await tester.pumpAndSettle();

        // Clica no chip "Peito"
        await tester.ensureVisible(find.byKey(const Key('muscle_chip_Peito')));
        await tester.tap(find.byKey(const Key('muscle_chip_Peito')));
        await tester.pumpAndSettle();

        // O chip Peito está selecionado
        final peitoChip = tester.widget<FilterChip>(
          find.byKey(const Key('muscle_chip_Peito')),
        );
        expect(peitoChip.selected, isTrue);

        // 2. A lista de exercícios muda reativamente para exercícios de Pernas
        final pernasExercises = [
          ExerciseProgressItem(
            exerciseId: 'ex-squat',
            name: 'Agachamento Livre',
            primaryMuscles: const ['quadriceps'],
            lastWeightKg: 100.0,
            previousWeightKg: 90.0,
            variation: WeightVariationType.up,
            lastSessionDate: DateTime(2026, 10, 11),
          ),
        ];

        exercisesController.add(pernasExercises);
        await tester.pumpAndSettle();

        // O chip "Peito" não existe mais
        expect(find.byKey(const Key('muscle_chip_Peito')), findsNothing);

        // O chip "Todos" está selecionado
        final allChip = tester.widget<FilterChip>(
          find.byKey(const Key('muscle_chip_all')),
        );
        expect(allChip.selected, isTrue);

        // E o exercício da nova lista está visível (a lista NÃO ficou vazia)
        expect(find.text('Agachamento Livre'), findsOneWidget);

        await exercisesController.close();
      },
    );

    testWidgets('trocar de ficha mantém a posição da rolagem', (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      final templateB = StreamController<List<ExerciseProgressItem>>();
      addTearDown(templateB.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...calendarAndStreakOverrides,
            templatesWithCompletedSessionsProvider.overrideWith(
              (ref) => Stream.value(mockTemplates),
            ),
            exercisesProgressForSelectedWorkoutProvider.overrideWith(
              (ref) => ref.watch(selectedWorkoutFilterProvider) == 'template-b'
                  ? templateB.stream
                  : Stream.value(mockExercisesTemplateA),
            ),
            selectedTemplateVolumeProgressionProvider.overrideWith((ref) {
              ref.watch(selectedWorkoutFilterProvider);
              return Stream.value(mockVolumePoints);
            }),
          ],
          child: const MaterialApp(home: ProgressPage()),
        ),
      );
      await tester.pumpAndSettle();

      final chipB = find.text('Treino B - Pernas');
      await tester.ensureVisible(chipB);
      await tester.pumpAndSettle();

      ScrollPosition position() => tester
          .state<ScrollableState>(
            find
                .ancestor(
                  of: find.byType(WorkoutSelectorBar),
                  matching: find.byWidgetPredicate(
                    (w) =>
                        w is Scrollable &&
                        w.axisDirection == AxisDirection.down,
                  ),
                )
                .first,
          )
          .position;
      final offset = position().pixels;
      expect(offset, greaterThan(0));

      await tester.tap(chipB);
      await tester.pump();

      // Enquanto os dados da ficha nova não chegam, a página não é recriada.
      expect(find.byType(ProgressPageSkeleton), findsNothing);
      expect(position().pixels, offset);

      templateB.add(mockExercisesTemplateA);
      await tester.pumpAndSettle();

      expect(position().pixels, offset);
    });

    testWidgets('renderiza sem overflow em tema escuro', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...calendarAndStreakOverrides,
            templatesWithCompletedSessionsProvider.overrideWith(
              (ref) => Stream.value(mockTemplates),
            ),
            selectedTemplateVolumeProgressionProvider.overrideWith(
              (ref) => Stream.value(mockVolumePoints),
            ),
            exercisesProgressForSelectedWorkoutProvider.overrideWith(
              (ref) => Stream.value(mockExercisesTemplateA),
            ),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: const ProgressPage(),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.byType(ProgressPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
