import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:olimpus/core/database/app_database.dart';
import 'package:olimpus/core/database/sync/sync_queue_service.dart';
import 'package:olimpus/core/database/sync/sync_remote_gateway.dart';
import 'package:olimpus/core/utils/uuid_v4.dart';
import 'package:olimpus/features/workout/data/datasources/catalog_revision_store.dart';
import 'package:olimpus/features/workout/data/datasources/exercise_catalog_remote_datasource.dart';
import 'package:olimpus/features/workout/data/datasources/workout_session_local_datasource.dart';
import 'package:olimpus/features/workout/data/datasources/workout_template_local_datasource.dart';
import 'package:olimpus/features/workout/data/repositories/free_workout_repository.dart';
import 'package:olimpus/features/workout/data/repositories/workout_session_repository_impl.dart';
import 'package:olimpus/features/workout/data/repositories/workout_template_repository_impl.dart';
import 'package:olimpus/features/workout/domain/entities/template_exercise_item.dart';
import 'package:olimpus/features/workout/domain/entities/workout_session_entity.dart';
import 'package:olimpus/features/workout/domain/entities/workout_template_entity.dart';

class _MockSyncGateway extends Mock implements SyncRemoteGateway {}

class _MockCatalogRemoteDataSource extends Mock
    implements IExerciseCatalogRemoteDataSource {}

class _FakeCatalogRevisionStore implements CatalogRevisionStore {
  @override
  int read() => 1;

  @override
  Future<void> write(int value) async {}
}

void main() {
  late AppDatabase db;
  late _MockSyncGateway gateway;
  late SyncQueueService syncQueue;
  late WorkoutTemplateLocalDataSource templateLocalDataSource;
  late WorkoutSessionLocalDataSource sessionLocalDataSource;
  late WorkoutTemplateRepositoryImpl templateRepository;
  late WorkoutSessionRepositoryImpl sessionRepository;
  late FreeWorkoutRepository freeWorkoutRepository;

  const userId = 'user-123';
  final exerciseId = UuidV4.generate();

  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
  });

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    gateway = _MockSyncGateway();
    when(() => gateway.upsert(any(), any())).thenAnswer((_) async {});
    when(() => gateway.delete(any(), any())).thenAnswer((_) async {});

    syncQueue = SyncQueueService(
      db,
      gateway: gateway,
      retryScheduler: (_, _) {},
    );
    templateLocalDataSource = WorkoutTemplateLocalDataSource(db);
    sessionLocalDataSource = WorkoutSessionLocalDataSource(db);

    templateRepository = WorkoutTemplateRepositoryImpl(
      localDataSource: templateLocalDataSource,
      syncQueueService: syncQueue,
      catalogRevisionStore: _FakeCatalogRevisionStore(),
      catalogRemoteDataSource: _MockCatalogRemoteDataSource(),
    );

    sessionRepository = WorkoutSessionRepositoryImpl(
      localDataSource: sessionLocalDataSource,
      syncQueueService: syncQueue,
    );

    freeWorkoutRepository = FreeWorkoutRepository(db);

    // Cadastra exercício no catálogo local
    await db
        .into(db.exerciseLibraryTable)
        .insert(
          ExerciseLibraryTableCompanion.insert(
            id: exerciseId,
            remoteId: Value(exerciseId),
            externalId: 'ex-bench-press',
            name: 'Supino Reto',
            synced: const Value(true),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  WorkoutTemplateEntity createTemplate({
    required String templateId,
    required String name,
  }) {
    return WorkoutTemplateEntity(
      id: templateId,
      userId: userId,
      name: name,
      exercises: [
        TemplateExerciseItem(
          id: UuidV4.generate(),
          templateId: templateId,
          exerciseId: exerciseId,
          exerciseName: 'Supino Reto',
          sortOrder: 0,
          targetSets: 3,
          targetReps: 10,
        ),
      ],
      updatedAt: DateTime.now().toUtc(),
    );
  }

  group('Correção da exclusão de ficha (#133)', () {
    test('sessão em andamento da ficha excluída é descartada e sua exclusão é propagada ao servidor se já sincronizada, sem confundi-la com treino livre', () async {
      final templateId = UuidV4.generate();
      final template = createTemplate(templateId: templateId, name: 'Treino A');

      // 1. Salva a ficha e sincroniza
      await templateRepository.saveTemplate(template);
      await syncQueue.processQueue();

      // 2. Inicia sessão para a ficha e sincroniza a sessão inicial
      final sessionId = await sessionRepository.startSession(
        userId: userId,
        template: template,
      );
      await syncQueue.processQueue();

      // Verifica que a sessão está salva e sincronizada localmente
      final sessionBefore = await sessionLocalDataSource.getSession(sessionId);
      expect(sessionBefore, isNotNull);
      expect(sessionBefore!.completedAt, isNull);
      expect(sessionBefore.synced, isTrue);

      // 3. Cria também um treino livre em andamento
      await freeWorkoutRepository.completeSet(
        userId: userId,
        exerciseId: exerciseId,
        reps: 10,
        weightKg: 50.0,
      );
      final freeSessionBefore =
          await (db.select(db.workoutSessions)
                ..where((s) => s.userId.equals(userId) & s.templateId.isNull()))
              .getSingle();
      expect(freeSessionBefore.completedAt, isNull);

      // 4. Exclui a ficha
      await templateRepository.deleteTemplate(templateId);

      // ── VERIFICAÇÕES ──
      // A sessão em andamento da ficha excluída DEVE ser descartada
      final sessionAfter = await sessionLocalDataSource.getSession(sessionId);
      expect(
        sessionAfter,
        isNull,
        reason: 'A sessão em andamento da ficha excluída deve ser descartada do banco local',
      );

      // As séries da sessão em andamento da ficha também devem ter sido deletadas
      final setsAfter = await sessionLocalDataSource.getSetsOf(sessionId);
      expect(setsAfter, isEmpty);

      // A exclusão da sessão DEVE ser propagada ao servidor
      // Como o gateway estava online, o delete foi enviado ao gateway
      verify(() => gateway.delete('workout_sessions', sessionId)).called(1);

      // O treino livre em andamento NÃO PODE ser descartado nem confundido
      final freeSessionAfter =
          await (db.select(db.workoutSessions)
                ..where((s) => s.userId.equals(userId) & s.templateId.isNull()))
              .getSingleOrNull();
      expect(
        freeSessionAfter,
        isNotNull,
        reason: 'Treino livre em andamento não pode ser afetado',
      );
      expect(freeSessionAfter!.id, freeSessionBefore.id);
    });

    test('ficha criada e excluída offline com sessões concluídas: zera template_id local e ajusta upserts pendentes na SyncQueue', () async {
      // Simulador offline: gateway falha
      when(() => gateway.upsert(any(), any())).thenThrow(Exception('offline'));
      when(() => gateway.delete(any(), any())).thenThrow(Exception('offline'));

      final templateId = UuidV4.generate();
      final template = createTemplate(templateId: templateId, name: 'Treino B');

      // 1. Salva ficha offline (enfileira na SyncQueue)
      await templateRepository.saveTemplate(template);

      // 2. Inicia sessão, completa uma série e conclui a sessão offline
      final sessionId = await sessionRepository.startSession(
        userId: userId,
        template: template,
      );
      final sets = await sessionLocalDataSource.getSetsOf(sessionId);
      await sessionRepository.updateSet(
        SessionSet(
          id: sets.first.id,
          sessionId: sessionId,
          exerciseId: exerciseId,
          setNumber: 1,
          weightKg: 60.0,
          reps: 10,
          completed: true,
        ),
      );
      await sessionRepository.completeSession(sessionId);

      // Verifica que os upserts da sessão na SyncQueue apontam para templateId
      final queueBefore =
          await (db.select(db.syncQueue)..where(
                (q) =>
                    q.targetTable.equals('workout_sessions') &
                    q.recordId.equals(sessionId) &
                    q.operation.equals('upsert'),
              ))
              .get();
      expect(queueBefore, isNotEmpty);
      for (final entry in queueBefore) {
        final payload = jsonDecode(entry.payload) as Map<String, dynamic>;
        expect(payload['template_id'], templateId);
      }

      // 3. Exclui a ficha offline
      await templateRepository.deleteTemplate(templateId);

      // ── VERIFICAÇÕES ──
      // Sessão concluída DEVE ser preservada no banco local, mas com template_id nulo
      final sessionAfter = await sessionLocalDataSource.getSession(sessionId);
      expect(
        sessionAfter,
        isNotNull,
        reason: 'Sessão concluída deve ser preservada',
      );
      expect(
        sessionAfter!.completedAt,
        isNotNull,
        reason: 'Sessão deve continuar concluída',
      );
      expect(
        sessionAfter.templateId,
        isNull,
        reason: 'template_id da sessão local deve ser zerado (null)',
      );

      // Na SyncQueue, TODOS os upserts pendentes da sessão DEVEM ter template_id ajustado para null
      final queueAfter =
          await (db.select(db.syncQueue)..where(
                (q) =>
                    q.targetTable.equals('workout_sessions') &
                    q.recordId.equals(sessionId) &
                    q.operation.equals('upsert'),
              ))
              .get();
      expect(queueAfter, isNotEmpty);
      for (final entry in queueAfter) {
        final payload = jsonDecode(entry.payload) as Map<String, dynamic>;
        expect(
          payload['template_id'],
          isNull,
          reason: 'O upsert pendente na SyncQueue deve ter template_id zerado para não violar FK ao reconectar',
        );
      }
    });

    test('sessão em andamento criada offline: é descartada localmente e enfileira delete na SyncQueue antes do delete da ficha', () async {
      // Simulador offline: gateway falha
      when(() => gateway.upsert(any(), any())).thenThrow(Exception('offline'));
      when(() => gateway.delete(any(), any())).thenThrow(Exception('offline'));

      final templateId = UuidV4.generate();
      final template = createTemplate(templateId: templateId, name: 'Treino C');

      await templateRepository.saveTemplate(template);

      // Inicia sessão offline (upsert fica pendente na SyncQueue, synced = false)
      final sessionId = await sessionRepository.startSession(
        userId: userId,
        template: template,
      );

      final sessionBefore = await sessionLocalDataSource.getSession(sessionId);
      expect(sessionBefore, isNotNull);
      expect(sessionBefore!.synced, isFalse);

      // Exclui a ficha offline
      await templateRepository.deleteTemplate(templateId);

      // A sessão deve ter sido descartada localmente
      expect(await sessionLocalDataSource.getSession(sessionId), isNull);

      // Na SyncQueue:
      // 1. Não deve haver nenhum upsert residual da sessão
      final queueEntries = await db.select(db.syncQueue).get();
      final sessionUpserts = queueEntries.where(
        (q) =>
            q.targetTable == 'workout_sessions' &&
            q.recordId == sessionId &&
            q.operation == 'upsert',
      );
      expect(sessionUpserts, isEmpty);

      // 2. Deve haver a operação de delete da sessão (idempotente)
      final sessionDeletes = queueEntries.where(
        (q) =>
            q.targetTable == 'workout_sessions' &&
            q.recordId == sessionId &&
            q.operation == 'delete',
      );
      expect(sessionDeletes, hasLength(1));

      // 3. Ordem FIFO: o delete de workout_sessions vem antes do delete de workout_templates
      final sessionDeleteIndex = queueEntries.indexWhere(
        (q) =>
            q.targetTable == 'workout_sessions' &&
            q.recordId == sessionId &&
            q.operation == 'delete',
      );
      final templateDeleteIndex = queueEntries.indexWhere(
        (q) =>
            q.targetTable == 'workout_templates' &&
            q.recordId == templateId &&
            q.operation == 'delete',
      );
      expect(
        sessionDeleteIndex < templateDeleteIndex,
        isTrue,
        reason:
            'O delete da sessão deve preceder o delete da ficha na fila FIFO',
      );
    });

    test('sessão em andamento sincronizada mas excluída offline: enfileira delete na SyncQueue', () async {
      final templateId = UuidV4.generate();
      final template = createTemplate(templateId: templateId, name: 'Treino D');

      // 1. Salva a ficha e inicia sessão com sucesso online
      await templateRepository.saveTemplate(template);
      final sessionId = await sessionRepository.startSession(
        userId: userId,
        template: template,
      );
      await syncQueue.processQueue();

      final sessionBefore = await sessionLocalDataSource.getSession(sessionId);
      expect(sessionBefore, isNotNull);
      expect(sessionBefore!.synced, isTrue);

      // 2. Fica offline e exclui a ficha
      when(() => gateway.delete(any(), any())).thenThrow(Exception('offline'));

      await templateRepository.deleteTemplate(templateId);

      // Sessão descartada localmente
      expect(await sessionLocalDataSource.getSession(sessionId), isNull);

      // Na SyncQueue deve haver a entrada de delete da sessão
      final queueEntries = await db.select(db.syncQueue).get();
      final sessionDelete = queueEntries.where(
        (q) =>
            q.targetTable == 'workout_sessions' &&
            q.recordId == sessionId &&
            q.operation == 'delete',
      );
      expect(
        sessionDelete,
        hasLength(1),
        reason: 'Delete da sessão sincronizada deve permanecer na fila quando offline',
      );
    });

    test('sessão em andamento já enviada, depois editada (synced=false), ficha excluída: enfileira delete na SyncQueue', () async {
      final templateId = UuidV4.generate();
      final template = createTemplate(templateId: templateId, name: 'Treino E');

      // 1. Salva a ficha e inicia sessão com sucesso online
      await templateRepository.saveTemplate(template);
      final sessionId = await sessionRepository.startSession(
        userId: userId,
        template: template,
      );
      await syncQueue.processQueue();

      final sessionBefore = await sessionLocalDataSource.getSession(sessionId);
      expect(sessionBefore, isNotNull);
      expect(sessionBefore!.synced, isTrue);

      // 2. Edição local marca a sessão como synced=false (ex.: edição ou upsert em voo)
      await (db.update(db.workoutSessions)
            ..where((s) => s.id.equals(sessionId)))
          .write(const WorkoutSessionsCompanion(synced: Value(false)));

      // Simula estar offline para inspeção da fila
      when(() => gateway.delete(any(), any())).thenThrow(Exception('offline'));

      // 3. Exclui a ficha
      await templateRepository.deleteTemplate(templateId);

      // A sessão deve ter sido descartada localmente
      expect(await sessionLocalDataSource.getSession(sessionId), isNull);

      // Na SyncQueue DEVE haver a entrada de delete da sessão, mesmo com synced=false
      final queueEntries = await db.select(db.syncQueue).get();
      final sessionDelete = queueEntries.where(
        (q) =>
            q.targetTable == 'workout_sessions' &&
            q.recordId == sessionId &&
            q.operation == 'delete',
      );
      expect(
        sessionDelete,
        hasLength(1),
        reason: 'Delete deve ser enfileirado para sessão em andamento mesmo se synced=false',
      );
    });
  });
}
