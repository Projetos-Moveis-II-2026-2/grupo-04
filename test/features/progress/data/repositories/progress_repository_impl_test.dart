import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/core/database/app_database.dart';
import 'package:olimpus/features/progress/data/repositories/progress_repository_impl.dart';
import 'package:olimpus/features/progress/domain/entities/exercise_progress_item.dart';

void main() {
  late AppDatabase db;
  late ProgressRepositoryImpl repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repository = ProgressRepositoryImpl(db: db);
  });

  tearDown(() async {
    await db.close();
  });

  group('ProgressRepositoryImpl', () {
    const userA = 'user-a';
    const userB = 'user-b';
    const exBench = 'ex-bench';
    const exSquat = 'ex-squat';

    setUp(() async {
      // Popula a biblioteca de exercícios para teste
      await db
          .into(db.exerciseLibraryTable)
          .insert(
            ExerciseLibraryTableCompanion.insert(
              id: exBench,
              remoteId: const Value('remote-bench-uuid'),
              externalId: 'Barbell_Bench_Press',
              name: 'Supino Reto com Barra',
              synced: const Value(true),
              updatedAt: DateTime.now(),
            ),
          );

      await db
          .into(db.exerciseLibraryTable)
          .insert(
            ExerciseLibraryTableCompanion.insert(
              id: exSquat,
              remoteId: const Value('remote-squat-uuid'),
              externalId: 'Barbell_Squat',
              name: 'Agachamento Livre',
              synced: const Value(true),
              updatedAt: DateTime.now(),
            ),
          );
    });

    test('watchExerciseLoadProgression calcula carga máxima correta com 2+ sessões e ignora completed=false', () async {
      final date1 = DateTime(2026, 9, 1, 10, 0);
      final date2 = DateTime(2026, 9, 5, 10, 0);
      final date3 = DateTime(2026, 9, 10, 10, 0);

      // Sessão 1 (Data 1):
      // Série 1: 50 kg (completed: true)
      // Série 2: 60 kg (completed: true) -> Max 60 kg
      // Série 3: 70 kg (completed: false) -> deve ser ignorada!
      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: 'sess-1',
              userId: userA,
              startedAt: date1,
              completedAt: Value(date1),
              updatedAt: date1,
            ),
          );
      await db
          .into(db.exerciseSets)
          .insert(
            ExerciseSetsCompanion.insert(
              id: 's1-set1',
              sessionId: 'sess-1',
              exerciseId: exBench,
              setNumber: 1,
              weightKg: const Value(50.0),
              completed: const Value(true),
              createdAt: date1,
              updatedAt: date1,
            ),
          );
      await db
          .into(db.exerciseSets)
          .insert(
            ExerciseSetsCompanion.insert(
              id: 's1-set2',
              sessionId: 'sess-1',
              exerciseId: exBench,
              setNumber: 2,
              weightKg: const Value(60.0),
              completed: const Value(true),
              createdAt: date1,
              updatedAt: date1,
            ),
          );
      await db
          .into(db.exerciseSets)
          .insert(
            ExerciseSetsCompanion.insert(
              id: 's1-set3',
              sessionId: 'sess-1',
              exerciseId: exBench,
              setNumber: 3,
              weightKg: const Value(70.0),
              completed: const Value(false),
              createdAt: date1,
              updatedAt: date1,
            ),
          );

      // Sessão 2 (Data 2):
      // Série 1: 62.5 kg (completed: true)
      // Série 2: 65.0 kg (completed: true) -> Max 65 kg
      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: 'sess-2',
              userId: userA,
              startedAt: date2,
              completedAt: Value(date2),
              updatedAt: date2,
            ),
          );
      await db
          .into(db.exerciseSets)
          .insert(
            ExerciseSetsCompanion.insert(
              id: 's2-set1',
              sessionId: 'sess-2',
              exerciseId: exBench,
              setNumber: 1,
              weightKg: const Value(62.5),
              completed: const Value(true),
              createdAt: date2,
              updatedAt: date2,
            ),
          );
      await db
          .into(db.exerciseSets)
          .insert(
            ExerciseSetsCompanion.insert(
              id: 's2-set2',
              sessionId: 'sess-2',
              exerciseId: exBench,
              setNumber: 2,
              weightKg: const Value(65.0),
              completed: const Value(true),
              createdAt: date2,
              updatedAt: date2,
            ),
          );

      // Sessão 3 (Data 3 - de outro usuário, com carga maior; deve ser ignorada para userA)
      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: 'sess-3',
              userId: userB,
              startedAt: date3,
              completedAt: Value(date3),
              updatedAt: date3,
            ),
          );
      await db
          .into(db.exerciseSets)
          .insert(
            ExerciseSetsCompanion.insert(
              id: 's3-set1',
              sessionId: 'sess-3',
              exerciseId: exBench,
              setNumber: 1,
              weightKg: const Value(999.0),
              completed: const Value(true),
              createdAt: date3,
              updatedAt: date3,
            ),
          );

      final points = await repository
          .watchExerciseLoadProgression(userId: userA, exerciseId: exBench)
          .first;

      expect(points.length, 2);
      expect(points[0].sessionId, 'sess-1');
      expect(points[0].date, date1);
      expect(points[0].maxWeightKg, 60.0);

      expect(points[1].sessionId, 'sess-2');
      expect(points[1].date, date2);
      expect(points[1].maxWeightKg, 65.0);
    });

    test(
      'ordena cronologicamente mesmo se sessões forem inseridas fora de ordem',
      () async {
        final earlierDate = DateTime(2026, 8, 1, 10, 0);
        final laterDate = DateTime(2026, 8, 15, 10, 0);

        // Insere primeiro a sessão mais recente
        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 'sess-later',
                userId: userA,
                startedAt: laterDate,
                completedAt: Value(laterDate),
                updatedAt: laterDate,
              ),
            );
        await db
            .into(db.exerciseSets)
            .insert(
              ExerciseSetsCompanion.insert(
                id: 'set-later',
                sessionId: 'sess-later',
                exerciseId: exBench,
                setNumber: 1,
                weightKg: const Value(80.0),
                completed: const Value(true),
                createdAt: laterDate,
                updatedAt: laterDate,
              ),
            );

        // Insere depois a sessão mais antiga
        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 'sess-earlier',
                userId: userA,
                startedAt: earlierDate,
                completedAt: Value(earlierDate),
                updatedAt: earlierDate,
              ),
            );
        await db
            .into(db.exerciseSets)
            .insert(
              ExerciseSetsCompanion.insert(
                id: 'set-earlier',
                sessionId: 'sess-earlier',
                exerciseId: exBench,
                setNumber: 1,
                weightKg: const Value(75.0),
                completed: const Value(true),
                createdAt: earlierDate,
                updatedAt: earlierDate,
              ),
            );

        final points = await repository
            .watchExerciseLoadProgression(userId: userA, exerciseId: exBench)
            .first;

        expect(points.length, 2);
        expect(points[0].sessionId, 'sess-earlier');
        expect(points[0].date, earlierDate);
        expect(points[0].maxWeightKg, 75.0);

        expect(points[1].sessionId, 'sess-later');
        expect(points[1].date, laterDate);
        expect(points[1].maxWeightKg, 80.0);
      },
    );

    test('identifica exercício através de remoteId e externalId', () async {
      final date = DateTime(2026, 9, 1);

      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: 'sess-remote',
              userId: userA,
              startedAt: date,
              completedAt: Value(date),
              updatedAt: date,
            ),
          );

      // Série gravada com o remoteId do Supabase ('remote-bench-uuid') em vez do id local
      await db
          .into(db.exerciseSets)
          .insert(
            ExerciseSetsCompanion.insert(
              id: 'set-remote',
              sessionId: 'sess-remote',
              exerciseId: 'remote-bench-uuid',
              setNumber: 1,
              weightKg: const Value(72.0),
              completed: const Value(true),
              createdAt: date,
              updatedAt: date,
            ),
          );

      // Consultando pelo id canônico exBench ('ex-bench')
      final points = await repository
          .watchExerciseLoadProgression(userId: userA, exerciseId: exBench)
          .first;

      expect(points.length, 1);
      expect(points.first.maxWeightKg, 72.0);
    });

    test('watchExerciseLoadProgression ignora sessões em andamento (completedAt == null)', () async {
      final date1 = DateTime(2026, 9, 1, 10, 0);
      final date2 = DateTime(2026, 9, 5, 10, 0);

      // Sessão 1: concluída (completedAt != null) com carga 50.0
      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: 'sess-completed',
              userId: userA,
              startedAt: date1,
              completedAt: Value(date1.add(const Duration(hours: 1))),
              updatedAt: date1,
            ),
          );
      await db
          .into(db.exerciseSets)
          .insert(
            ExerciseSetsCompanion.insert(
              id: 'set-completed',
              sessionId: 'sess-completed',
              exerciseId: exBench,
              setNumber: 1,
              weightKg: const Value(50.0),
              completed: const Value(true),
              createdAt: date1,
              updatedAt: date1,
            ),
          );

      // Sessão 2: em andamento (completedAt == null) com carga 70.0
      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: 'sess-in-progress',
              userId: userA,
              startedAt: date2,
              completedAt: const Value(null),
              updatedAt: date2,
            ),
          );
      await db
          .into(db.exerciseSets)
          .insert(
            ExerciseSetsCompanion.insert(
              id: 'set-in-progress',
              sessionId: 'sess-in-progress',
              exerciseId: exBench,
              setNumber: 1,
              weightKg: const Value(70.0),
              completed: const Value(true),
              createdAt: date2,
              updatedAt: date2,
            ),
          );

      final points = await repository
          .watchExerciseLoadProgression(userId: userA, exerciseId: exBench)
          .first;

      // Deve conter apenas a sessão concluída, ignorando a sessão em andamento
      expect(points.length, 1);
      expect(points.first.sessionId, 'sess-completed');
      expect(points.first.maxWeightKg, 50.0);
    });

    test('seedDemoData insere 4 sessões progressivas e clearDemoData remove ficha demo e seus dados', () async {
      await repository.seedDemoData(userA);

      final hasDemo = await repository.watchHasDemoData(userA).first;
      expect(hasDemo, isTrue);

      final templates = await repository
          .watchTemplatesWithCompletedSessions(userA)
          .first;
      expect(
        templates.any((t) => t.id == ProgressRepositoryImpl.demoTemplateId),
        isTrue,
      );

      // Simula eventual inserção de templateExercise associado à ficha demo
      await db
          .into(db.templateExercises)
          .insert(
            TemplateExercisesCompanion.insert(
              id: 'demo-template-ex-1',
              templateId: ProgressRepositoryImpl.demoTemplateId,
              exerciseId: exBench,
              sortOrder: const Value(0),
              targetSets: const Value(3),
              targetReps: const Value(10),
              synced: const Value(false),
              updatedAt: DateTime.now(),
            ),
          );

      final exercises = await repository
          .watchExercisesProgress(userId: userA, templateId: null)
          .first;
      expect(exercises.isNotEmpty, isTrue);

      final progression = await repository
          .watchExerciseLoadProgression(
            userId: userA,
            exerciseId: exercises.first.exerciseId,
          )
          .first;

      // 4 sessões criadas
      expect(progression.length, 4);

      // Verifica curva estritamente ascendente
      for (var i = 0; i < progression.length - 1; i++) {
        expect(
          progression[i + 1].maxWeightKg,
          greaterThan(progression[i].maxWeightKg),
          reason: 'Carga da sessão ${i + 1} deve ser maior que da sessão $i',
        );
      }

      // Agora limpa os dados de demonstração
      await repository.clearDemoData(userA);

      final hasDemoAfter = await repository.watchHasDemoData(userA).first;
      expect(hasDemoAfter, isFalse);

      final templatesAfter = await repository
          .watchTemplatesWithCompletedSessions(userA)
          .first;
      expect(templatesAfter, isEmpty);

      final exercisesAfter = await repository
          .watchExercisesProgress(userId: userA, templateId: null)
          .first;
      expect(exercisesAfter, isEmpty);

      // Verifica no banco Drift que ficha, templateExercises e sessões demo foram excluídos
      final templateInDb =
          await (db.select(db.workoutTemplates)..where(
                (t) => t.id.equals(ProgressRepositoryImpl.demoTemplateId),
              ))
              .getSingleOrNull();
      expect(templateInDb, isNull);

      final templateExercisesInDb =
          await (db.select(db.templateExercises)..where(
                (t) =>
                    t.templateId.equals(ProgressRepositoryImpl.demoTemplateId),
              ))
              .get();
      expect(templateExercisesInDb, isEmpty);

      final demoSessionsInDb =
          await (db.select(db.workoutSessions)..where(
                (t) => t.notes.equals(ProgressRepositoryImpl.demoNotesMarker),
              ))
              .get();
      expect(demoSessionsInDb, isEmpty);
    });

    group('Novas consultas da Issue #133', () {
      const templateA = 'template-a';
      const templateB = 'template-b';
      const templateC = 'template-c'; // Sem sessões concluídas

      setUp(() async {
        final now = DateTime(2026, 10, 1, 10, 0);

        // Insere templates
        await db
            .into(db.workoutTemplates)
            .insert(
              WorkoutTemplatesCompanion.insert(
                id: templateA,
                userId: userA,
                name: 'Treino A - Peito',
                updatedAt: now,
              ),
            );
        await db
            .into(db.workoutTemplates)
            .insert(
              WorkoutTemplatesCompanion.insert(
                id: templateB,
                userId: userA,
                name: 'Treino B - Pernas',
                updatedAt: now,
              ),
            );
        await db
            .into(db.workoutTemplates)
            .insert(
              WorkoutTemplatesCompanion.insert(
                id: templateC,
                userId: userA,
                name: 'Treino C - Costas',
                updatedAt: now,
              ),
            );
      });

      test('watchTemplatesWithCompletedSessions retorna apenas fichas existentes com sessões concluídas ordenadas pela mais recente', () async {
        final d1 = DateTime(2026, 10, 5, 10, 0);
        final d2 = DateTime(2026, 10, 10, 10, 0);
        final d3 = DateTime(2026, 10, 15, 10, 0);

        // Sessão do Treino A concluída em d1
        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 'sess-a-1',
                userId: userA,
                templateId: const Value(templateA),
                startedAt: d1,
                completedAt: Value(d1.add(const Duration(hours: 1))),
                totalVolumeKg: const Value(1200.0),
                updatedAt: d1,
              ),
            );

        // Sessão do Treino B concluída em d2 (mais recente que Treino A)
        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 'sess-b-1',
                userId: userA,
                templateId: const Value(templateB),
                startedAt: d2,
                completedAt: Value(d2.add(const Duration(hours: 1))),
                totalVolumeKg: const Value(2500.0),
                updatedAt: d2,
              ),
            );

        // Sessão do Treino C NÃO concluída (completedAt = null)
        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 'sess-c-1',
                userId: userA,
                templateId: const Value(templateC),
                startedAt: d3,
                completedAt: const Value(null),
                updatedAt: d3,
              ),
            );

        // Sessão de treino livre concluída (templateId = null)
        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 'sess-free-1',
                userId: userA,
                templateId: const Value(null),
                startedAt: d3,
                completedAt: Value(d3.add(const Duration(hours: 1))),
                updatedAt: d3,
              ),
            );

        final templates = await repository
            .watchTemplatesWithCompletedSessions(userA)
            .first;

        // Somente Treino B e Treino A (Treino C não concluído e Treino Livre não é ficha)
        expect(templates.length, 2);
        // Treino B é mais recente (d2 > d1), logo vem primeiro
        expect(templates[0].id, templateB);
        expect(templates[0].name, 'Treino B - Pernas');
        expect(templates[1].id, templateA);
        expect(templates[1].name, 'Treino A - Peito');
      });

      test('watchTemplateVolumeProgression retorna volumes das sessões concluídas em ordem cronológica', () async {
        final d1 = DateTime(2026, 10, 2, 10, 0);
        final d2 = DateTime(2026, 10, 8, 10, 0);

        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 'sess-v-2',
                userId: userA,
                templateId: const Value(templateA),
                startedAt: d2,
                completedAt: Value(d2.add(const Duration(hours: 1))),
                totalVolumeKg: const Value(1500.0),
                updatedAt: d2,
              ),
            );
        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 'sess-v-1',
                userId: userA,
                templateId: const Value(templateA),
                startedAt: d1,
                completedAt: Value(d1.add(const Duration(hours: 1))),
                totalVolumeKg: const Value(1200.0),
                updatedAt: d1,
              ),
            );

        final volumes = await repository
            .watchTemplateVolumeProgression(
              userId: userA,
              templateId: templateA,
            )
            .first;

        expect(volumes.length, 2);
        expect(volumes[0].sessionId, 'sess-v-1');
        expect(volumes[0].volumeKg, 1200.0);
        expect(volumes[1].sessionId, 'sess-v-2');
        expect(volumes[1].volumeKg, 1500.0);
      });

      test('watchExercisesProgress calcula variação de carga (up, down, stable, none) e filtra por ficha', () async {
        final d1 = DateTime(2026, 10, 1, 10, 0);
        final d2 = DateTime(2026, 10, 5, 10, 0);
        final d3 = DateTime(2026, 10, 10, 10, 0);

        // Sessão 1 do Treino A: Supino com 60 kg (completed: true)
        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 's-ex-1',
                userId: userA,
                templateId: const Value(templateA),
                startedAt: d1,
                completedAt: Value(d1.add(const Duration(hours: 1))),
                updatedAt: d1,
              ),
            );
        await db
            .into(db.exerciseSets)
            .insert(
              ExerciseSetsCompanion.insert(
                id: 'set-ex-1',
                sessionId: 's-ex-1',
                exerciseId: exBench,
                setNumber: 1,
                weightKg: const Value(60.0),
                completed: const Value(true),
                createdAt: d1,
                updatedAt: d1,
              ),
            );

        // Sessão 2 do Treino A: Supino com 65 kg (alta!)
        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 's-ex-2',
                userId: userA,
                templateId: const Value(templateA),
                startedAt: d2,
                completedAt: Value(d2.add(const Duration(hours: 1))),
                updatedAt: d2,
              ),
            );
        await db
            .into(db.exerciseSets)
            .insert(
              ExerciseSetsCompanion.insert(
                id: 'set-ex-2',
                sessionId: 's-ex-2',
                exerciseId: exBench,
                setNumber: 1,
                weightKg: const Value(65.0),
                completed: const Value(true),
                createdAt: d2,
                updatedAt: d2,
              ),
            );

        // Sessão do Treino B: Agachamento com 100 kg (1 sessão só -> variation: none)
        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 's-ex-3',
                userId: userA,
                templateId: const Value(templateB),
                startedAt: d3,
                completedAt: Value(d3.add(const Duration(hours: 1))),
                updatedAt: d3,
              ),
            );
        await db
            .into(db.exerciseSets)
            .insert(
              ExerciseSetsCompanion.insert(
                id: 'set-ex-3',
                sessionId: 's-ex-3',
                exerciseId: exSquat,
                setNumber: 1,
                weightKg: const Value(100.0),
                completed: const Value(true),
                createdAt: d3,
                updatedAt: d3,
              ),
            );

        // 1. Filtrando por Treino A
        final listA = await repository
            .watchExercisesProgress(userId: userA, templateId: templateA)
            .first;

        expect(listA.length, 1);
        expect(listA.first.exerciseId, exBench);
        expect(listA.first.lastWeightKg, 65.0);
        expect(listA.first.previousWeightKg, 60.0);
        expect(listA.first.variation, WeightVariationType.up);
        expect(listA.first.weightDiffKg, 5.0);

        // 2. Filtrando por Treino B
        final listB = await repository
            .watchExercisesProgress(userId: userA, templateId: templateB)
            .first;

        expect(listB.length, 1);
        expect(listB.first.exerciseId, exSquat);
        expect(listB.first.lastWeightKg, 100.0);
        expect(listB.first.previousWeightKg, isNull);
        expect(listB.first.variation, WeightVariationType.none);

        // 3. Filtrando por Todos (templateId == null)
        final listAll = await repository
            .watchExercisesProgress(userId: userA, templateId: null)
            .first;

        expect(listAll.length, 2);
        expect(listAll.any((e) => e.exerciseId == exBench), isTrue);
        expect(listAll.any((e) => e.exerciseId == exSquat), isTrue);
      });

      test('exercícios sem série concluída com carga não aparecem em watchExercisesProgress', () async {
        final now = DateTime(2026, 10, 20, 10, 0);

        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 'sess-no-weight',
                userId: userA,
                templateId: const Value(templateA),
                startedAt: now,
                completedAt: Value(now.add(const Duration(hours: 1))),
                updatedAt: now,
              ),
            );

        // Série não concluída
        await db
            .into(db.exerciseSets)
            .insert(
              ExerciseSetsCompanion.insert(
                id: 'set-not-completed',
                sessionId: 'sess-no-weight',
                exerciseId: exBench,
                setNumber: 1,
                weightKg: const Value(80.0),
                completed: const Value(false),
                createdAt: now,
                updatedAt: now,
              ),
            );

        // Série com peso 0
        await db
            .into(db.exerciseSets)
            .insert(
              ExerciseSetsCompanion.insert(
                id: 'set-zero-weight',
                sessionId: 'sess-no-weight',
                exerciseId: exSquat,
                setNumber: 1,
                weightKg: const Value(0.0),
                completed: const Value(true),
                createdAt: now,
                updatedAt: now,
              ),
            );

        final result = await repository
            .watchExercisesProgress(userId: userA, templateId: templateA)
            .first;

        expect(result, isEmpty);
      });

      test('um exercício presente em duas fichas mostra a mesma curva completa em watchExerciseLoadProgression', () async {
        final d1 = DateTime(2026, 10, 1, 10, 0);
        final d2 = DateTime(2026, 10, 5, 10, 0);

        // Supino feito no Treino A com 60 kg
        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 'sess-cross-a',
                userId: userA,
                templateId: const Value(templateA),
                startedAt: d1,
                completedAt: Value(d1.add(const Duration(hours: 1))),
                updatedAt: d1,
              ),
            );
        await db
            .into(db.exerciseSets)
            .insert(
              ExerciseSetsCompanion.insert(
                id: 'set-cross-1',
                sessionId: 'sess-cross-a',
                exerciseId: exBench,
                setNumber: 1,
                weightKg: const Value(60.0),
                completed: const Value(true),
                createdAt: d1,
                updatedAt: d1,
              ),
            );

        // Supino feito no Treino B com 65 kg
        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: 'sess-cross-b',
                userId: userA,
                templateId: const Value(templateB),
                startedAt: d2,
                completedAt: Value(d2.add(const Duration(hours: 1))),
                updatedAt: d2,
              ),
            );
        await db
            .into(db.exerciseSets)
            .insert(
              ExerciseSetsCompanion.insert(
                id: 'set-cross-2',
                sessionId: 'sess-cross-b',
                exerciseId: exBench,
                setNumber: 1,
                weightKg: const Value(65.0),
                completed: const Value(true),
                createdAt: d2,
                updatedAt: d2,
              ),
            );

        // A consulta de curva do exercício (usada no detalhe) retorna ambas as sessões
        final progression = await repository
            .watchExerciseLoadProgression(userId: userA, exerciseId: exBench)
            .first;

        expect(progression.length, 2);
        expect(progression[0].maxWeightKg, 60.0);
        expect(progression[1].maxWeightKg, 65.0);
      });
    });
  });
}
