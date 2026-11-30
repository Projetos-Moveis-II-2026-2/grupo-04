import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:olimpus/core/database/app_database.dart';
import 'package:olimpus/core/database/exercise_uuid_resolver.dart';
import 'package:olimpus/core/database/sync/sync_queue_service.dart';
import 'package:olimpus/core/database/sync/sync_remote_gateway.dart';
import 'package:olimpus/core/utils/uuid_v4.dart';
import 'package:olimpus/features/workout/data/datasources/exercise_catalog_remote_datasource.dart';
import 'package:olimpus/features/workout/data/datasources/workout_session_local_datasource.dart';
import 'package:olimpus/features/workout/data/datasources/workout_template_local_datasource.dart';
import 'package:olimpus/features/workout/data/repositories/workout_session_repository_impl.dart';
import 'package:olimpus/features/workout/domain/entities/empty_workout_exception.dart';
import 'package:olimpus/features/workout/domain/entities/template_exercise_item.dart';
import 'package:olimpus/features/workout/domain/entities/workout_session_entity.dart';
import 'package:olimpus/features/workout/domain/entities/workout_template_entity.dart';
import 'package:olimpus/features/workout/domain/usecases/workout_session_usecases.dart';

class _MockSyncGateway extends Mock implements SyncRemoteGateway {}

class _MockCatalogRemote extends Mock
    implements IExerciseCatalogRemoteDataSource {}

void main() {
  late AppDatabase db;
  late SyncQueueService syncQueue;
  late WorkoutSessionRepositoryImpl repository;
  late WorkoutTemplateEntity template;

  const userId = 'user-1';
  final benchId = UuidV4.generate();
  final squatId = UuidV4.generate();

  setUpAll(() => registerFallbackValue(<String, dynamic>{}));

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    // Gateway offline: tudo permanece na fila para inspeção.
    final gateway = _MockSyncGateway();
    when(() => gateway.upsert(any(), any())).thenThrow(Exception('offline'));
    when(() => gateway.delete(any(), any())).thenThrow(Exception('offline'));
    syncQueue = SyncQueueService(
      db,
      gateway: gateway,
      retryScheduler: (_, _) {},
    );
    repository = WorkoutSessionRepositoryImpl(
      localDataSource: WorkoutSessionLocalDataSource(db),
      syncQueueService: syncQueue,
    );

    final now = DateTime.now();
    for (final (id, name) in [
      (benchId, 'Supino reto'),
      (squatId, 'Agachamento'),
    ]) {
      await db
          .into(db.exerciseLibraryTable)
          .insert(
            ExerciseLibraryTableCompanion.insert(
              id: id,
              remoteId: Value(id),
              externalId: 'slug-$name',
              name: name,
              updatedAt: now,
            ),
          );
    }

    final templateId = UuidV4.generate();
    template = WorkoutTemplateEntity(
      id: templateId,
      userId: userId,
      name: 'Treino A',
      updatedAt: now,
      exercises: [
        TemplateExerciseItem(
          id: UuidV4.generate(),
          templateId: templateId,
          exerciseId: squatId,
          exerciseName: 'Agachamento',
          sortOrder: 0,
          targetSets: 2,
          targetReps: 8,
        ),
        TemplateExerciseItem(
          id: UuidV4.generate(),
          templateId: templateId,
          exerciseId: benchId,
          exerciseName: 'Supino reto',
          sortOrder: 1,
          targetSets: 3,
          targetReps: 10,
        ),
      ],
    );
    await WorkoutTemplateLocalDataSource(db).saveTemplate(template);
  });

  tearDown(() => db.close());

  Future<WorkoutSessionEntity> current(String id) async =>
      (await repository.watchSession(id).first)!;

  Future<List<SyncQueueEntry>> queue() =>
      (db.select(db.syncQueue)..orderBy([(q) => OrderingTerm.asc(q.id)])).get();

  test(
    'inicia sessão a partir da ficha com séries planejadas na ordem da ficha',
    () async {
      final id = await StartWorkoutSession(repository)(
        userId: userId,
        template: template,
      );
      final session = await current(id);

      expect(session.templateName, 'Treino A');
      expect(session.completedAt, isNull);
      expect(session.exercises.map((e) => e.exerciseName), [
        'Agachamento',
        'Supino reto',
      ]);
      expect(session.exercises[0].sets, hasLength(2));
      expect(session.exercises[1].sets, hasLength(3));
      expect(session.exercises[1].sets.first.reps, 10);
      expect(session.exercises[1].sets.first.weightKg, isNull);
      expect(session.exercises[1].previousSets, isEmpty);

      // Retomar: iniciar a mesma ficha de novo devolve a sessão em andamento.
      expect(
        await repository.startSession(userId: userId, template: template),
        id,
      );

      final entries = await queue();
      expect(entries.single.targetTable, 'workout_sessions');
    },
  );

  test(
    'Verificação #39: mesmo exercício em 2 sessões → contraste e histórico',
    () async {
      // ── Sessão 1 ──
      final s1 = await repository.startSession(
        userId: userId,
        template: template,
      );
      var session = await current(s1);
      final benchSets = session.exercises[1].sets;
      await repository.updateSet(
        benchSets[0].copyWith(weightKg: 60, reps: 10, completed: true),
      );
      await repository.updateSet(
        benchSets[1].copyWith(weightKg: 62.5, reps: 8, completed: true),
      );
      // Série 3 fica sem concluir → descartada ao concluir a sessão.
      await repository.completeSession(s1);

      final row1 = await (db.select(
        db.workoutSessions,
      )..where((s) => s.id.equals(s1))).getSingle();
      expect(row1.completedAt, isNotNull);
      expect(row1.totalVolumeKg, 60 * 10 + 62.5 * 8);
      final remaining = await (db.select(
        db.exerciseSets,
      )..where((s) => s.sessionId.equals(s1))).get();
      expect(remaining, hasLength(2));

      // ── Sessão 2 ──
      final s2 = await repository.startSession(
        userId: userId,
        template: template,
      );
      expect(s2, isNot(s1));
      session = await current(s2);
      final bench = session.exercises[1];

      // Contraste: carga anterior lado a lado por número de série.
      expect(bench.previousSets.map((s) => (s.weightKg, s.reps)), [
        (60.0, 10),
        (62.5, 8),
      ]);
      expect(bench.previousFor(1)!.weightKg, 60);
      expect(bench.previousFor(2)!.weightKg, 62.5);
      // Pré-preenchimento a partir da última sessão.
      expect(bench.sets[0].weightKg, 60);
      expect(bench.sets[1].weightKg, 62.5);
      expect(bench.sets[2].weightKg, 62.5);
      // Agachamento não foi treinado na sessão 1.
      expect(session.exercises[0].previousSets, isEmpty);

      await repository.updateSet(
        bench.sets[0].copyWith(weightKg: 65, reps: 10, completed: true),
      );
      await repository.completeSession(s2);

      // Histórico: a próxima sessão compara com a sessão 2, não com a 1.
      final s3 = await repository.startSession(
        userId: userId,
        template: template,
      );
      final next = (await current(s3)).exercises[1];
      expect(next.previousSets.map((s) => s.weightKg), [65.0]);

      final completed = await (db.select(
        db.workoutSessions,
      )..where((s) => s.completedAt.isNotNull())).get();
      expect(completed, hasLength(2));
    },
  );

  test('fila de sync: dedup por série, delete ao desmarcar, sessão antes das séries', () async {
    final id = await repository.startSession(
      userId: userId,
      template: template,
    );
    final set = (await current(id)).exercises[1].sets.first;

    await repository.updateSet(set.copyWith(weightKg: 40, completed: true));
    await repository.updateSet(set.copyWith(weightKg: 45, completed: true));

    var entries = await queue();
    expect(entries.map((e) => e.targetTable), [
      'workout_sessions',
      'exercise_sets',
    ]);
    final payload = jsonDecode(entries.last.payload) as Map<String, dynamic>;
    expect(payload['weight_kg'], 45);
    expect(payload['session_id'], id);
    expect(entries.last.operation, 'upsert');

    await repository.updateSet(set.copyWith(weightKg: 45, completed: false));
    entries = await queue();
    expect(entries.last.operation, 'delete');
    expect(
      entries.where((e) => e.targetTable == 'exercise_sets'),
      hasLength(1),
    );

    final local = await (db.select(
      db.exerciseSets,
    )..where((s) => s.id.equals(set.id))).getSingle();
    expect(local.synced, isFalse);

    // Conclui outra série para permitir conclusão normal do treino
    final otherSet = (await current(id)).exercises[0].sets.first;
    await repository.updateSet(
      otherSet.copyWith(weightKg: 80, completed: true),
    );

    await repository.completeSession(id);
    entries = await queue();
    expect(entries.first.targetTable, 'workout_sessions');
    final last = jsonDecode(entries.last.payload) as Map<String, dynamic>;
    expect(entries.last.targetTable, 'workout_sessions');
    expect(last['completed_at'], isNotNull);
  });

  test('adicionar série copia peso/reps da última', () async {
    final id = await repository.startSession(
      userId: userId,
      template: template,
    );
    final squat = (await current(id)).exercises[0];
    await repository.updateSet(squat.sets.last.copyWith(weightKg: 100));
    await AddSessionSet(repository)(sessionId: id, exerciseId: squatId);

    final sets = (await current(id)).exercises[0].sets;
    expect(sets, hasLength(3));
    expect(sets.last.setNumber, 3);
    expect(sets.last.weightKg, 100);
    expect(sets.last.reps, 8);
    expect(sets.last.completed, isFalse);
  });

  test('usecases validam entrada', () {
    expect(
      () => StartWorkoutSession(repository)(
        userId: userId,
        template: template.copyWith(exercises: const []),
      ),
      throwsArgumentError,
    );
    expect(
      () => UpdateSessionSet(repository)(
        const SessionSet(
          id: 'x',
          sessionId: 's',
          exerciseId: 'e',
          setNumber: 1,
          weightKg: -1,
        ),
      ),
      throwsArgumentError,
    );
  });

  group('resolução de slug ao enfileirar séries (offline-first)', () {
    test('traduz slug via banco local no payload sem alterar exerciseId local nem chamar rede', () async {
      final remoteCatalog = _MockCatalogRemote();
      final resolver = ExerciseUuidResolver(
        db,
        remoteDataSource: remoteCatalog,
      );
      final repoWithResolver = WorkoutSessionRepositoryImpl(
        localDataSource: WorkoutSessionLocalDataSource(db),
        syncQueueService: syncQueue,
        exerciseUuidResolver: resolver,
      );

      final remoteUuid = UuidV4.generate();
      final now = DateTime.now().toUtc();
      await db
          .into(db.exerciseLibraryTable)
          .insert(
            ExerciseLibraryTableCompanion.insert(
              id: '3_4_Sit-Up',
              remoteId: Value(remoteUuid),
              externalId: '3_4_Sit-Up',
              name: 'Abdominal 3/4',
              updatedAt: now,
            ),
          );

      final slugTemplateId = UuidV4.generate();
      final slugTemplate = WorkoutTemplateEntity(
        id: slugTemplateId,
        userId: userId,
        name: 'Treino Abdômen',
        updatedAt: now,
        exercises: [
          TemplateExerciseItem(
            id: UuidV4.generate(),
            templateId: slugTemplateId,
            exerciseId: '3_4_Sit-Up',
            exerciseName: 'Abdominal 3/4',
            sortOrder: 0,
            targetSets: 1,
            targetReps: 15,
          ),
        ],
      );

      final sessionId = await repoWithResolver.startSession(
        userId: userId,
        template: slugTemplate,
      );
      final set = (await current(sessionId)).exercises.single.sets.single;

      await repoWithResolver.updateSet(
        set.copyWith(weightKg: 10, reps: 15, completed: true),
      );

      // Nunca toca no remoto durante o salvamento da série.
      verifyNever(() => remoteCatalog.resolveExerciseUuid(any()));

      // ID gravado localmente na tabela exercise_sets permanece o slug original.
      final localRow = await (db.select(
        db.exerciseSets,
      )..where((s) => s.id.equals(set.id))).getSingle();
      expect(localRow.exerciseId, '3_4_Sit-Up');

      // Payload enfileirado para o Supabase já contém o UUID remoto.
      final entries = await queue();
      final setEntry = entries.lastWhere(
        (e) => e.targetTable == 'exercise_sets',
      );
      final payload = jsonDecode(setEntry.payload) as Map<String, dynamic>;
      expect(payload['exercise_id'], remoteUuid);
    });

    test('quando slug não tem UUID local ainda, grava offline sem rede e mantém na fila', () async {
      final remoteCatalog = _MockCatalogRemote();
      final resolver = ExerciseUuidResolver(
        db,
        remoteDataSource: remoteCatalog,
      );
      final repoWithResolver = WorkoutSessionRepositoryImpl(
        localDataSource: WorkoutSessionLocalDataSource(db),
        syncQueueService: syncQueue,
        exerciseUuidResolver: resolver,
      );

      final now = DateTime.now().toUtc();
      await db
          .into(db.exerciseLibraryTable)
          .insert(
            ExerciseLibraryTableCompanion.insert(
              id: 'Air_Bike',
              externalId: 'Air_Bike',
              name: 'Bicicleta no ar',
              updatedAt: now,
            ),
          );

      final slugTemplateId = UuidV4.generate();
      final slugTemplate = WorkoutTemplateEntity(
        id: slugTemplateId,
        userId: userId,
        name: 'Treino Core',
        updatedAt: now,
        exercises: [
          TemplateExerciseItem(
            id: UuidV4.generate(),
            templateId: slugTemplateId,
            exerciseId: 'Air_Bike',
            exerciseName: 'Bicicleta no ar',
            sortOrder: 0,
            targetSets: 1,
            targetReps: 20,
          ),
        ],
      );

      final sessionId = await repoWithResolver.startSession(
        userId: userId,
        template: slugTemplate,
      );
      final set = (await current(sessionId)).exercises.single.sets.single;

      await repoWithResolver.updateSet(
        set.copyWith(weightKg: 0, reps: 20, completed: true),
      );

      verifyNever(() => remoteCatalog.resolveExerciseUuid(any()));

      final localRow = await (db.select(
        db.exerciseSets,
      )..where((s) => s.id.equals(set.id))).getSingle();
      expect(localRow.exerciseId, 'Air_Bike');

      final entries = await queue();
      final setEntry = entries.lastWhere(
        (e) => e.targetTable == 'exercise_sets',
      );
      final payload = jsonDecode(setEntry.payload) as Map<String, dynamic>;
      expect(payload['exercise_id'], 'Air_Bike');
    });
  });

  group('bloqueio e descarte de treino sem séries', () {
    test('bloqueio com zero séries: completeSession lança EmptyWorkoutException e não conclui', () async {
      final id = await repository.startSession(
        userId: userId,
        template: template,
      );

      // Nenhuma série concluída
      expect(
        () => repository.completeSession(id),
        throwsA(isA<EmptyWorkoutException>()),
      );

      final row = await (db.select(
        db.workoutSessions,
      )..where((s) => s.id.equals(id))).getSingle();
      expect(row.completedAt, isNull);
    });

    test('descarte de sessão nunca enviada (offline): limpa upserts e enfileira delete idempotente', () async {
      final id = await repository.startSession(
        userId: userId,
        template: template,
      );
      final session = await current(id);
      final firstSet = session.exercises.first.sets.first;

      // Marca uma série e desmarca, deixando histórico na fila
      await repository.updateSet(firstSet.copyWith(completed: true));
      await repository.updateSet(firstSet.copyWith(completed: false));

      var entries = await queue();
      expect(entries, isNotEmpty);
      expect(entries.any((e) => e.recordId == id), isTrue);

      // Descarte explícito da sessão
      await repository.discardSession(id);

      // 1. Removida localmente do banco Drift
      final localSessions = await (db.select(
        db.workoutSessions,
      )..where((s) => s.id.equals(id))).get();
      expect(localSessions, isEmpty);

      final localSets = await (db.select(
        db.exerciseSets,
      )..where((s) => s.sessionId.equals(id))).get();
      expect(localSets, isEmpty);

      // 2. Na SyncQueue: upserts antigos foram limpos e apenas o delete idempotente da sessão está na fila
      entries = await queue();
      expect(entries.map((e) => (e.targetTable, e.operation)), [
        ('workout_sessions', 'delete'),
      ]);
      expect(entries.single.recordId, id);
    });

    test('descarte de sessão enviada e alterada offline (synced false): sempre enfileira delete da sessão', () async {
      final id = await repository.startSession(
        userId: userId,
        template: template,
      );

      // Simula que a sessão já subiu para o Supabase, mas uma edição offline marcou synced = false
      await (db.update(db.workoutSessions)..where((s) => s.id.equals(id)))
          .write(const WorkoutSessionsCompanion(synced: Value(false)));

      // Limpa a fila antes do descarte
      await (db.delete(db.syncQueue)).go();

      // Descarte
      await repository.discardSession(id);

      // Localmente tudo foi removido
      final localSessions = await (db.select(
        db.workoutSessions,
      )..where((s) => s.id.equals(id))).get();
      expect(localSessions, isEmpty);

      // Na SyncQueue: delete da sessão foi enfileirado mesmo com synced=false
      final entries = await queue();
      expect(entries.map((e) => (e.targetTable, e.operation)), [
        ('workout_sessions', 'delete'),
      ]);
      expect(entries.single.recordId, id);
    });

    test('flush concorrente: delete enfileirado durante upsert em andamento é processado e não fica parado', () async {
      final onlineGateway = _MockSyncGateway();
      final operations = <(String, String, String)>[];
      final upsertStarted = Completer<void>();
      final canFinishUpsert = Completer<void>();

      when(() => onlineGateway.upsert(any(), any())).thenAnswer((inv) async {
        final table = inv.positionalArguments[0] as String;
        final payload = inv.positionalArguments[1] as Map<String, dynamic>;
        operations.add((table, payload['id'] as String, 'upsert'));
        if (!upsertStarted.isCompleted) {
          upsertStarted.complete();
        }
        await canFinishUpsert.future;
      });

      when(() => onlineGateway.delete(any(), any())).thenAnswer((inv) async {
        final table = inv.positionalArguments[0] as String;
        final recordId = inv.positionalArguments[1] as String;
        operations.add((table, recordId, 'delete'));
      });

      final dynamicQueue = SyncQueueService(db, gateway: onlineGateway);
      final dynamicRepo = WorkoutSessionRepositoryImpl(
        localDataSource: WorkoutSessionLocalDataSource(db),
        syncQueueService: dynamicQueue,
      );

      // Inicia a sessão - dispara upsert no gateway que fica pausado
      final sessionId = await dynamicRepo.startSession(
        userId: userId,
        template: template,
      );
      await upsertStarted.future;

      // Enquanto o upsert ainda está em voo, o usuário descarta o treino
      final discardFuture = dynamicRepo.discardSession(sessionId);

      // Libera o término do upsert
      canFinishUpsert.complete();
      await discardFuture;

      // Aguarda o término da drenagem
      await dynamicQueue.processQueue();

      // A fila deve estar totalmente vazia (o delete foi processado após o upsert)
      final entries = await queue();
      expect(entries, isEmpty);

      // O gateway recebeu primeiro o upsert e logo depois o delete da sessão
      expect(operations.where((op) => op.$1 == 'workout_sessions'), [
        ('workout_sessions', sessionId, 'upsert'),
        ('workout_sessions', sessionId, 'delete'),
      ]);
    });

    test(
      'conclusão normal: com ao menos uma série concluída, conclui com sucesso',
      () async {
        final id = await repository.startSession(
          userId: userId,
          template: template,
        );
        final set = (await current(id)).exercises.first.sets.first;

        await repository.updateSet(
          set.copyWith(weightKg: 70, reps: 10, completed: true),
        );

        await repository.completeSession(id);

        final row = await (db.select(
          db.workoutSessions,
        )..where((s) => s.id.equals(id))).getSingle();
        expect(row.completedAt, isNotNull);
        expect(row.totalVolumeKg, 700);
      },
    );
  });
}
