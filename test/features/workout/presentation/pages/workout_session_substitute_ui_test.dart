import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:olimpus/core/notifications/local_notification_service.dart';
import 'package:olimpus/core/providers.dart';
import 'package:olimpus/features/exercise/data/datasources/substitute_datasource.dart';
import 'package:olimpus/features/exercise/domain/repositories/i_substitute_repository.dart';
import 'package:olimpus/features/exercise/presentation/providers/substitution_provider.dart';
import 'package:olimpus/features/workout/domain/entities/workout_session_entity.dart';
import 'package:olimpus/features/workout/domain/entities/workout_template_entity.dart';
import 'package:olimpus/features/workout/domain/repositories/i_workout_session_repository.dart';
import 'package:olimpus/features/workout/presentation/pages/workout_session_page.dart';
import 'package:olimpus/features/workout/presentation/providers/workout_session_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSessionRepository implements IWorkoutSessionRepository {
  _FakeSessionRepository(this.session);

  WorkoutSessionEntity session;
  final _controller = StreamController<WorkoutSessionEntity?>.broadcast();
  String? substitutedOldId;
  String? substitutedNewId;

  void emit() => _controller.add(session);

  @override
  Stream<WorkoutSessionEntity?> watchSession(String sessionId) async* {
    yield session;
    yield* _controller.stream;
  }

  @override
  Future<void> updateSet(SessionSet set) async {}

  @override
  Future<void> addSet({
    required String sessionId,
    required String exerciseId,
  }) async {}

  @override
  Future<void> completeSession(String sessionId) async {}

  @override
  Future<String> startSession({
    required String userId,
    required WorkoutTemplateEntity template,
  }) async => session.id;

  @override
  Future<void> substituteExercise({
    required String sessionId,
    required String oldExerciseId,
    required String newExerciseId,
  }) async {
    substitutedOldId = oldExerciseId;
    substitutedNewId = newExerciseId;

    // Atualiza a sessão simulando a substituição
    final exercises = <SessionExercise>[];
    for (final ex in session.exercises) {
      if (ex.exerciseId == oldExerciseId) {
        final done = ex.sets.where((s) => s.completed).toList();
        final pending = ex.sets.where((s) => !s.completed).toList();
        if (done.isNotEmpty) {
          exercises.add(
            SessionExercise(
              exerciseId: ex.exerciseId,
              exerciseName: ex.exerciseName,
              sets: done,
            ),
          );
        }
        exercises.add(
          SessionExercise(
            exerciseId: newExerciseId,
            exerciseName: 'Supino Halteres',
            sets: [
              for (var i = 0; i < pending.length; i++)
                SessionSet(
                  id: pending[i].id,
                  sessionId: sessionId,
                  exerciseId: newExerciseId,
                  setNumber: i + 1,
                  completed: false,
                ),
            ],
          ),
        );
      } else {
        exercises.add(ex);
      }
    }

    session = WorkoutSessionEntity(
      id: session.id,
      userId: session.userId,
      startedAt: session.startedAt,
      exercises: exercises,
    );
    emit();
  }
}

class _MockNotifications extends Mock implements LocalNotificationService {}

class _MockSubstituteRepository extends Mock implements ISubstituteRepository {}

void main() {
  late _MockSubstituteRepository mockSubstituteRepo;
  late _MockNotifications mockNotifications;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    mockSubstituteRepo = _MockSubstituteRepository();
    mockNotifications = _MockNotifications();
  });

  Widget createWidget({
    required _FakeSessionRepository repository,
    required _MockSubstituteRepository substituteRepo,
  }) {
    return ProviderScope(
      overrides: [
        workoutSessionRepositoryProvider.overrideWithValue(repository),
        substituteRepositoryProvider.overrideWithValue(substituteRepo),
        localNotificationServiceProvider.overrideWithValue(mockNotifications),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const MaterialApp(home: WorkoutSessionPage(sessionId: 'sess-1')),
    );
  }

  testWidgets(
    'ação "Substituir exercício" oculta em sessão concluída e visível em sessão ativa',
    (tester) async {
      final activeSession = WorkoutSessionEntity(
        id: 'sess-1',
        userId: 'u1',
        startedAt: DateTime.now(),
        exercises: const [
          SessionExercise(
            exerciseId: 'ex-1',
            exerciseName: 'Supino Barra',
            sets: [
              SessionSet(
                id: 's1',
                sessionId: 'sess-1',
                exerciseId: 'ex-1',
                setNumber: 1,
                completed: false,
              ),
            ],
          ),
        ],
      );

      final repo = _FakeSessionRepository(activeSession);
      await tester.pumpWidget(
        createWidget(repository: repo, substituteRepo: mockSubstituteRepo),
      );
      await tester.pumpAndSettle();

      // Na sessão ativa, o botão de substituição aparece
      expect(find.byTooltip('Substituir exercício'), findsOneWidget);

      // Agora com sessão concluída:
      final completedSession = WorkoutSessionEntity(
        id: 'sess-1',
        userId: 'u1',
        startedAt: DateTime.now(),
        completedAt: DateTime.now(),
        exercises: const [
          SessionExercise(
            exerciseId: 'ex-1',
            exerciseName: 'Supino Barra',
            sets: [
              SessionSet(
                id: 's1',
                sessionId: 'sess-1',
                exerciseId: 'ex-1',
                setNumber: 1,
                completed: true,
              ),
            ],
          ),
        ],
      );

      final repoCompleted = _FakeSessionRepository(completedSession);
      await tester.pumpWidget(
        createWidget(
          repository: repoCompleted,
          substituteRepo: mockSubstituteRepo,
        ),
      );
      await tester.pumpAndSettle();

      // Na sessão concluída, o botão de substituição FICA OCULTO!
      expect(find.byTooltip('Substituir exercício'), findsNothing);
    },
  );

  testWidgets('se não houver série pendente no exercício, avisa e não troca', (
    tester,
  ) async {
    final session = WorkoutSessionEntity(
      id: 'sess-1',
      userId: 'u1',
      startedAt: DateTime.now(),
      exercises: const [
        SessionExercise(
          exerciseId: 'ex-1',
          exerciseName: 'Supino Barra',
          sets: [
            SessionSet(
              id: 's1',
              sessionId: 'sess-1',
              exerciseId: 'ex-1',
              setNumber: 1,
              completed: true, // Já concluída!
            ),
          ],
        ),
      ],
    );

    final repo = _FakeSessionRepository(session);
    await tester.pumpWidget(
      createWidget(repository: repo, substituteRepo: mockSubstituteRepo),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Substituir exercício'));
    await tester.pumpAndSettle();

    expect(
      find.text('Não há séries pendentes para substituir neste exercício.'),
      findsOneWidget,
    );
    expect(repo.substitutedOldId, isNull);
  });

  testWidgets(
    'quando há séries pendentes, abre sheet, substitui no repositório e atualiza tela',
    (tester) async {
      final session = WorkoutSessionEntity(
        id: 'sess-1',
        userId: 'u1',
        startedAt: DateTime.now(),
        exercises: const [
          SessionExercise(
            exerciseId: 'ex-1',
            exerciseName: 'Supino Barra',
            sets: [
              SessionSet(
                id: 's1',
                sessionId: 'sess-1',
                exerciseId: 'ex-1',
                setNumber: 1,
                completed: false, // Pendente!
              ),
            ],
          ),
        ],
      );

      when(
        () => mockSubstituteRepo.getSubstitutes(
          exerciseId: 'ex-1',
          userId: any(named: 'userId'),
        ),
      ).thenAnswer(
        (_) async => const [
          SubstituteSuggestion(
            id: 'ex-dumbbell',
            name: 'Supino Halteres',
            equipment: 'dumbbell',
            imageUrl: null,
          ),
        ],
      );

      when(
        () => mockSubstituteRepo.getCachedAiSubstitutes(
          exerciseId: any(named: 'exerciseId'),
          userId: any(named: 'userId'),
        ),
      ).thenReturn(null);

      when(
        () => mockSubstituteRepo.resolveCatalogExercise(
          'ex-dumbbell',
          fallbackName: any(named: 'fallbackName'),
          fallbackImageUrl: any(named: 'fallbackImageUrl'),
          fallbackEquipment: any(named: 'fallbackEquipment'),
        ),
      ).thenAnswer(
        (_) async => const SubstituteSuggestion(
          id: 'ex-dumbbell',
          name: 'Supino Halteres',
          equipment: 'dumbbell',
          imageUrl: null,
        ),
      );

      final repo = _FakeSessionRepository(session);
      await tester.pumpWidget(
        createWidget(repository: repo, substituteRepo: mockSubstituteRepo),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Substituir exercício'));
      await tester.pumpAndSettle();

      expect(find.text('Substituir exercício'), findsOneWidget);
      expect(find.text('Supino Halteres'), findsOneWidget);

      await tester.tap(find.text('Supino Halteres'));
      await tester.pumpAndSettle();

      expect(repo.substitutedOldId, 'ex-1');
      expect(repo.substitutedNewId, 'ex-dumbbell');
      expect(find.text('Supino Halteres'), findsOneWidget);
    },
  );
}
