import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:olimpus/core/database/app_database.dart';
import 'package:olimpus/core/database/sync/sync_queue_service.dart';
import 'package:olimpus/core/database/sync/sync_remote_gateway.dart';
import 'package:olimpus/core/utils/uuid_v4.dart';
import 'package:olimpus/features/workout/data/datasources/workout_session_local_datasource.dart';
import 'package:olimpus/features/workout/data/datasources/workout_template_local_datasource.dart';
import 'package:olimpus/features/workout/data/repositories/workout_session_repository_impl.dart';
import 'package:olimpus/features/workout/domain/entities/template_exercise_item.dart';
import 'package:olimpus/features/workout/domain/entities/workout_session_entity.dart';
import 'package:olimpus/features/workout/domain/entities/workout_template_entity.dart';

class _MockSyncGateway extends Mock implements SyncRemoteGateway {}

void main() {
  late AppDatabase db;
  late SyncQueueService syncQueue;
  late WorkoutSessionLocalDataSource localDataSource;
  late WorkoutSessionRepositoryImpl repository;
  late WorkoutTemplateEntity template;

  const userId = 'user-sub-test';
  final squatId = UuidV4.generate();
  final benchId = UuidV4.generate();
  final deadliftId = UuidV4.generate();
  final dumbbellBenchId = UuidV4.generate();

  setUpAll(() => registerFallbackValue(<String, dynamic>{}));

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    final gateway = _MockSyncGateway();
    when(() => gateway.upsert(any(), any())).thenThrow(Exception('offline'));
    when(() => gateway.delete(any(), any())).thenThrow(Exception('offline'));

    syncQueue = SyncQueueService(
      db,
      gateway: gateway,
      retryScheduler: (_, _) {},
    );
    localDataSource = WorkoutSessionLocalDataSource(db);
    repository = WorkoutSessionRepositoryImpl(
      localDataSource: localDataSource,
      syncQueueService: syncQueue,
    );

    final now = DateTime.now();
    for (final (id, name) in [
      (squatId, 'Agachamento Livre'),
      (benchId, 'Supino Reto Barra'),
      (deadliftId, 'Levantamento Terra'),
      (dumbbellBenchId, 'Supino Reto Halteres'),
    ]) {
      await db
          .into(db.exerciseLibraryTable)
          .insert(
            ExerciseLibraryTableCompanion.insert(
              id: id,
              remoteId: Value(id),
              externalId: 'slug-$id',
              name: name,
              updatedAt: now,
            ),
          );
    }

    final templateId = UuidV4.generate();
    template = WorkoutTemplateEntity(
      id: templateId,
      userId: userId,
      name: 'Treino Completo A',
      updatedAt: now,
      exercises: [
        TemplateExerciseItem(
          id: UuidV4.generate(),
          templateId: templateId,
          exerciseId: squatId,
          exerciseName: 'Agachamento Livre',
          sortOrder: 0,
          targetSets: 3,
          targetReps: 8,
        ),
        TemplateExerciseItem(
          id: UuidV4.generate(),
          templateId: templateId,
          exerciseId: benchId,
          exerciseName: 'Supino Reto Barra',
          sortOrder: 1,
          targetSets: 3,
          targetReps: 10,
        ),
        TemplateExerciseItem(
          id: UuidV4.generate(),
          templateId: templateId,
          exerciseId: deadliftId,
          exerciseName: 'Levantamento Terra',
          sortOrder: 2,
          targetSets: 3,
          targetReps: 5,
        ),
      ],
    );
    await WorkoutTemplateLocalDataSource(db).saveTemplate(template);
  });

  tearDown(() async {
    await db.close();
  });

  test('substituição move apenas séries pendentes, preserva concluídas e limpa fila de sync pendente', () async {
    final sessionId = await repository.startSession(
      userId: userId,
      template: template,
    );

    final sessionBefore = await repository.watchSession(sessionId).first;
    expect(sessionBefore, isNotNull);
    final benchExercise = sessionBefore!.exercises.firstWhere(
      (e) => e.exerciseId == benchId,
    );
    expect(benchExercise.sets, hasLength(3));

    // Conclui a série 1 do supino barra
    final firstSet = benchExercise.sets[0];
    await repository.updateSet(
      firstSet.copyWith(weightKg: 80, reps: 10, completed: true),
    );

    // Verifica fila de sync: série 1 concluída está na fila
    final queueBeforeSub = await db.select(db.syncQueue).get();
    final benchSet1InQueue = queueBeforeSub.any(
      (q) => q.targetTable == 'exercise_sets' && q.recordId == firstSet.id,
    );
    expect(benchSet1InQueue, isTrue);

    // Substitui o supino barra por supino halteres
    await repository.substituteExercise(
      sessionId: sessionId,
      oldExerciseId: benchId,
      newExerciseId: dumbbellBenchId,
    );

    final sessionAfter = await repository.watchSession(sessionId).first;
    expect(sessionAfter, isNotNull);

    // 1. O exercício antigo permanece com a série 1 concluída
    final oldEx = sessionAfter!.exercises.firstWhere(
      (e) => e.exerciseId == benchId,
    );
    expect(oldEx.sets, hasLength(1));
    expect(oldEx.sets.first.id, firstSet.id);
    expect(oldEx.sets.first.completed, isTrue);
    expect(oldEx.sets.first.weightKg, 80);

    // 2. O novo exercício assume as 2 séries que eram pendentes
    final newEx = sessionAfter.exercises.firstWhere(
      (e) => e.exerciseId == dumbbellBenchId,
    );
    expect(newEx.sets, hasLength(2));
    expect(newEx.sets.every((s) => !s.completed), isTrue);

    // 3. Numeração consistente começando de 1
    expect(newEx.sets[0].setNumber, 1);
    expect(newEx.sets[1].setNumber, 2);

    // 4. Sem histórico prévio do novo exercício, cargas vêm vazias (null)
    expect(newEx.sets[0].weightKg, isNull);
    expect(newEx.sets[1].weightKg, isNull);

    // 5. A ficha original NÃO foi alterada
    final templateExercisesInDb = await (db.select(
      db.templateExercises,
    )..where((t) => t.templateId.equals(template.id))).get();
    expect(
      templateExercisesInDb.map((e) => e.exerciseId),
      containsAll([squatId, benchId, deadliftId]),
    );
    expect(
      templateExercisesInDb.map((e) => e.exerciseId),
      isNot(contains(dumbbellBenchId)),
    );

    // 6. A série concluída antiga permaneceu na SyncQueue
    final queueAfterSub = await db.select(db.syncQueue).get();
    expect(
      queueAfterSub.any(
        (q) => q.targetTable == 'exercise_sets' && q.recordId == firstSet.id,
      ),
      isTrue,
    );
    // E nenhuma série pendente foi indevidamente para a fila de envio
    for (final s in newEx.sets) {
      expect(
        queueAfterSub.any(
          (q) => q.targetTable == 'exercise_sets' && q.recordId == s.id,
        ),
        isFalse,
      );
    }
  });

  test('cargas das séries movidas vêm da última sessão concluída do novo exercício', () async {
    // 1. Cria e conclui uma sessão histórica anterior contendo dumbbellBenchId
    final prevSessionId = UuidV4.generate();
    final prevCompletedAt = DateTime.now().subtract(const Duration(days: 2));
    await db
        .into(db.workoutSessions)
        .insert(
          WorkoutSessionsCompanion.insert(
            id: prevSessionId,
            userId: userId,
            startedAt: prevCompletedAt.subtract(const Duration(hours: 1)),
            completedAt: Value(prevCompletedAt),
            updatedAt: prevCompletedAt,
          ),
        );

    // Insere 2 séries concluídas de dumbbellBenchId com 24kg e 26kg
    for (final (setNum, weight) in [(1, 24.0), (2, 26.0)]) {
      final setId = UuidV4.generate();
      await db
          .into(db.exerciseSets)
          .insert(
            ExerciseSetsCompanion.insert(
              id: setId,
              sessionId: prevSessionId,
              exerciseId: dumbbellBenchId,
              setNumber: setNum,
              weightKg: Value(weight),
              reps: const Value(12),
              completed: const Value(true),
              createdAt: prevCompletedAt,
              updatedAt: prevCompletedAt,
            ),
          );
    }

    // 2. Inicia uma nova sessão da ficha
    final currentSessionId = await repository.startSession(
      userId: userId,
      template: template,
    );

    // Substitui todo o Supino Barra (3 séries pendentes) por Supino Halteres
    await repository.substituteExercise(
      sessionId: currentSessionId,
      oldExerciseId: benchId,
      newExerciseId: dumbbellBenchId,
    );

    final session = await repository.watchSession(currentSessionId).first;
    final newEx = session!.exercises.firstWhere(
      (e) => e.exerciseId == dumbbellBenchId,
    );

    expect(newEx.sets, hasLength(3));
    // Série 1 e 2 devem herdar as cargas históricas da última sessão (24kg e 26kg)
    expect(newEx.sets[0].weightKg, 24.0);
    expect(newEx.sets[0].reps, 12);
    expect(newEx.sets[1].weightKg, 26.0);
    expect(newEx.sets[1].reps, 12);
    // Série 3 herda o último valor conhecido (26kg)
    expect(newEx.sets[2].weightKg, 26.0);

    // A coluna "Anterior" (previousFor) funciona perfeitamente
    expect(newEx.previousFor(1)?.weightKg, 24.0);
    expect(newEx.previousFor(2)?.weightKg, 26.0);
  });

  test('se não houver série pendente, lança StateError e não troca', () async {
    final sessionId = await repository.startSession(
      userId: userId,
      template: template,
    );

    final sessionBefore = await repository.watchSession(sessionId).first;
    final squatExercise = sessionBefore!.exercises.firstWhere(
      (e) => e.exerciseId == squatId,
    );

    // Conclui todas as séries do agachamento
    for (final s in squatExercise.sets) {
      await repository.updateSet(
        s.copyWith(weightKg: 100, reps: 8, completed: true),
      );
    }

    // Tentar substituir deve falhar porque não há pendentes
    expect(
      () => repository.substituteExercise(
        sessionId: sessionId,
        oldExerciseId: squatId,
        newExerciseId: deadliftId,
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Não há séries pendentes'),
        ),
      ),
    );

    // O exercício permanece inalterado na sessão
    final sessionAfter = await repository.watchSession(sessionId).first;
    expect(sessionAfter!.exercises.any((e) => e.exerciseId == squatId), isTrue);
  });

  test('mantém a posição original do exercício na lista da sessão', () async {
    final sessionId = await repository.startSession(
      userId: userId,
      template: template,
    );

    // Ordem inicial: Squat (0), Bench (1), Deadlift (2)
    final initialSession = await repository.watchSession(sessionId).first;
    expect(initialSession!.exercises[0].exerciseId, squatId);
    expect(initialSession.exercises[1].exerciseId, benchId);
    expect(initialSession.exercises[2].exerciseId, deadliftId);

    // Substitui o exercício do meio (Bench -> DumbbellBench)
    await repository.substituteExercise(
      sessionId: sessionId,
      oldExerciseId: benchId,
      newExerciseId: dumbbellBenchId,
    );

    final afterSession = await repository.watchSession(sessionId).first;
    expect(afterSession!.exercises, hasLength(3));
    // Posição mantida exatamente no meio!
    expect(afterSession.exercises[0].exerciseId, squatId);
    expect(afterSession.exercises[1].exerciseId, dumbbellBenchId);
    expect(afterSession.exercises[2].exerciseId, deadliftId);
  });

  test('substituição preserva operação delete pendente na SyncQueue e limpa upserts obsoletos (Item 3)', () async {
    final sessionId = await repository.startSession(
      userId: userId,
      template: template,
    );

    final session = await repository.watchSession(sessionId).first;
    final benchEx = session!.exercises.firstWhere(
      (e) => e.exerciseId == benchId,
    );
    final set1 = benchEx.sets[0];
    final set2 = benchEx.sets[1];

    // 1. Marca série 1 como concluída e depois desmarca offline:
    // Isso enfileira uma operação 'delete' na SyncQueue para remover do servidor
    await repository.updateSet(set1.copyWith(completed: true, weightKg: 80));
    await repository.updateSet(set1.copyWith(completed: false));

    // 2. Simula um upsert residual para a série 2 na SyncQueue
    await db
        .into(db.syncQueue)
        .insert(
          SyncQueueCompanion.insert(
            targetTable: 'exercise_sets',
            recordId: set2.id,
            operation: 'upsert',
            payload: '{"id": "${set2.id}", "exercise_id": "$benchId"}',
            createdAt: DateTime.now(),
          ),
        );

    // Confirma o estado antes da substituição
    final queueBefore = await db.select(db.syncQueue).get();
    final deleteSet1Before = queueBefore.where(
      (q) =>
          q.targetTable == 'exercise_sets' &&
          q.recordId == set1.id &&
          q.operation == 'delete',
    );
    expect(deleteSet1Before, isNotEmpty);

    final upsertSet2Before = queueBefore.where(
      (q) =>
          q.targetTable == 'exercise_sets' &&
          q.recordId == set2.id &&
          q.operation == 'upsert',
    );
    expect(upsertSet2Before, isNotEmpty);

    // 3. Executa a substituição do exercício
    await repository.substituteExercise(
      sessionId: sessionId,
      oldExerciseId: benchId,
      newExerciseId: dumbbellBenchId,
    );

    // 4. Verifica a SyncQueue após substituição:
    // O 'delete' DEVE ter sido preservado para não deixar linha órfã no servidor!
    final queueAfter = await db.select(db.syncQueue).get();
    final deleteSet1After = queueAfter.where(
      (q) =>
          q.targetTable == 'exercise_sets' &&
          q.recordId == set1.id &&
          q.operation == 'delete',
    );
    expect(deleteSet1After, isNotEmpty);

    // O 'upsert' antigo obsoleto da série 2 DEVE ter sido removido!
    final upsertSet2After = queueAfter.where(
      (q) =>
          q.targetTable == 'exercise_sets' &&
          q.recordId == set2.id &&
          q.operation == 'upsert',
    );
    expect(upsertSet2After, isEmpty);
  });

  test('watchSession reemite automaticamente com nomes e imagens quando exercise_library for populada (Item 7)', () async {
    final uncataloguedId = UuidV4.generate();
    final customTemplateId = UuidV4.generate();
    final now = DateTime.now();

    final customTemplate = WorkoutTemplateEntity(
      id: customTemplateId,
      userId: userId,
      name: 'Treino Sem Catálogo Prévio',
      updatedAt: now,
      exercises: [
        TemplateExerciseItem(
          id: UuidV4.generate(),
          templateId: customTemplateId,
          exerciseId: uncataloguedId,
          exerciseName: 'Nome Provisório',
          sortOrder: 0,
          targetSets: 2,
          targetReps: 10,
        ),
      ],
    );

    final sessionId = await repository.startSession(
      userId: userId,
      template: customTemplate,
    );

    final emissions = <WorkoutSessionEntity>[];
    final sub = repository.watchSession(sessionId).listen((entity) {
      if (entity != null) emissions.add(entity);
    });
    addTearDown(sub.cancel);

    // Aguarda primeira emissão (catálogo vazio para este exercício)
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(emissions, isNotEmpty);
    expect(emissions.first.exercises.first.exerciseId, uncataloguedId);
    // Sem entrada no exercise_library, nome exibido é fallback/id e imagem é null
    expect(emissions.first.exercises.first.imageUrl, isNull);

    // Agora simula o catálogo sendo sincronizado via ensureCatalogSynced
    await db
        .into(db.exerciseLibraryTable)
        .insert(
          ExerciseLibraryTableCompanion.insert(
            id: uncataloguedId,
            remoteId: Value(uncataloguedId),
            externalId: 'slug-$uncataloguedId',
            name: 'Desenvolvimento Ombro Traduzido',
            imageUrls: const Value('https://exemplo.com/ombro.png'),
            updatedAt: DateTime.now(),
          ),
        );

    // Aguarda a reemissão reativa provocada pelo watch em exercise_library
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(emissions.length, greaterThanOrEqualTo(2));
    final latest = emissions.last;
    final updatedEx = latest.exercises.firstWhere(
      (e) => e.exerciseId == uncataloguedId,
    );
    // O nome e a imagem foram atualizados na tela aberta sem reload manual!
    expect(updatedEx.exerciseName, 'Desenvolvimento Ombro Traduzido');
    expect(updatedEx.imageUrl, 'https://exemplo.com/ombro.png');
  });
}
