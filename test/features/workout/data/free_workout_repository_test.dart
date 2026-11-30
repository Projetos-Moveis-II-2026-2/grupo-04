import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/core/database/app_database.dart';
import 'package:olimpus/core/utils/uuid.dart';
import 'package:olimpus/features/workout/data/repositories/free_workout_repository.dart';
import 'package:olimpus/features/workout/domain/entities/empty_workout_exception.dart';

void main() {
  late AppDatabase db;
  late FreeWorkoutRepository repository;
  const userId = 'user-test';
  const exerciseId = 'bench-press';

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repository = FreeWorkoutRepository(db);
  });

  tearDown(() => db.close());

  group('FreeWorkoutRepository', () {
    test(
      'bloqueio: finishWorkout sem sessão ativa lança EmptyWorkoutException',
      () async {
        expect(
          () => repository.finishWorkout(userId),
          throwsA(isA<EmptyWorkoutException>()),
        );
      },
    );

    test('bloqueio: finishWorkout com sessão mas sem séries concluídas lança EmptyWorkoutException', () async {
      final now = DateTime.now();
      final sessionId = generateUuid();
      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: sessionId,
              userId: userId,
              startedAt: now,
              updatedAt: now,
            ),
          );

      expect(
        () => repository.finishWorkout(userId),
        throwsA(isA<EmptyWorkoutException>()),
      );

      final session = await (db.select(
        db.workoutSessions,
      )..where((s) => s.id.equals(sessionId))).getSingle();
      expect(session.completedAt, isNull);
    });

    test('conclusão normal: finishWorkout com séries concluídas conclui e calcula volume', () async {
      await repository.completeSet(
        userId: userId,
        exerciseId: exerciseId,
        reps: 10,
        weightKg: 50.0,
      );
      await repository.completeSet(
        userId: userId,
        exerciseId: exerciseId,
        reps: 8,
        weightKg: 60.0,
      );

      await repository.finishWorkout(userId);

      final sessions = await (db.select(
        db.workoutSessions,
      )..where((s) => s.userId.equals(userId))).get();
      expect(sessions, hasLength(1));
      expect(sessions.first.completedAt, isNotNull);
      expect(sessions.first.totalVolumeKg, 10 * 50.0 + 8 * 60.0);
    });
  });
}
