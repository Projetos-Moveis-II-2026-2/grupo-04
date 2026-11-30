import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:olimpus/core/database/app_database.dart';

import '../../domain/entities/exercise_load_point.dart';
import '../../domain/entities/exercise_progress_item.dart';
import '../../domain/entities/monthly_workout_summary.dart';
import '../../domain/entities/user_exercise_summary.dart';
import '../../domain/entities/workout_progress_template.dart';
import '../../domain/entities/workout_volume_point.dart';
import '../../domain/repositories/i_progress_repository.dart';
import '../../domain/utils/calendar_utils.dart';

/// Implementação do repositório de progresso e evolução sobre o Drift (SQLite local).
///
/// Todas as consultas são estritamente de leitura sobre [WorkoutSessions],
/// [WorkoutTemplates], [ExerciseSets] e [ExerciseLibraryTable], respeitando o isolamento do fluxo de treino.
class ProgressRepositoryImpl implements IProgressRepository {
  final AppDatabase db;
  final DateTime Function() _now;

  ProgressRepositoryImpl({required this.db, DateTime Function()? nowProvider})
    : _now = nowProvider ?? DateTime.now;

  static const String demoNotesMarker = 'seed-demo';
  static const String demoTemplateId = 'demo-template-a';

  @override
  Stream<List<WorkoutProgressTemplate>> watchTemplatesWithCompletedSessions(
    String userId,
  ) {
    final query = db.select(db.workoutTemplates).join([
      innerJoin(
        db.workoutSessions,
        db.workoutSessions.templateId.equalsExp(db.workoutTemplates.id) &
            db.workoutSessions.userId.equals(userId) &
            db.workoutSessions.completedAt.isNotNull(),
      ),
    ])..where(db.workoutTemplates.userId.equals(userId));

    return query.watch().map((rows) {
      final Map<String, ({String name, DateTime lastDate})> templateMap = {};

      for (final row in rows) {
        final template = row.readTable(db.workoutTemplates);
        final session = row.readTable(db.workoutSessions);

        final current = templateMap[template.id];
        final sessionDate = session.startedAt;
        if (current == null || sessionDate.isAfter(current.lastDate)) {
          templateMap[template.id] = (
            name: template.name,
            lastDate: sessionDate,
          );
        }
      }

      final list = templateMap.entries.map((entry) {
        return WorkoutProgressTemplate(
          id: entry.key,
          name: entry.value.name,
          lastSessionDate: entry.value.lastDate,
        );
      }).toList();

      list.sort((a, b) => b.lastSessionDate.compareTo(a.lastSessionDate));
      return list;
    });
  }

  @override
  Stream<List<WorkoutVolumePoint>> watchTemplateVolumeProgression({
    required String userId,
    required String templateId,
  }) {
    final query = db.select(db.workoutSessions)
      ..where(
        (tbl) =>
            tbl.userId.equals(userId) &
            tbl.templateId.equals(templateId) &
            tbl.completedAt.isNotNull(),
      )
      ..orderBy([
        (tbl) =>
            OrderingTerm(expression: tbl.startedAt, mode: OrderingMode.asc),
      ]);

    return query.watch().map((sessions) {
      return sessions.map((s) {
        return WorkoutVolumePoint(
          sessionId: s.id,
          date: s.startedAt,
          volumeKg: s.totalVolumeKg ?? 0.0,
        );
      }).toList();
    });
  }

  @override
  Stream<List<ExerciseProgressItem>> watchExercisesProgress({
    required String userId,
    String? templateId,
  }) {
    final userFilter = db.workoutSessions.userId.equals(userId);
    final completedFilter = db.workoutSessions.completedAt.isNotNull();
    final templateFilter = templateId != null
        ? db.workoutSessions.templateId.equals(templateId)
        : const Constant(true);
    final setCompletedFilter = db.exerciseSets.completed.equals(true);
    final setWeightFilter =
        db.exerciseSets.weightKg.isNotNull() &
        db.exerciseSets.weightKg.isBiggerThanValue(0.0);

    final query =
        db.select(db.workoutSessions).join([
            innerJoin(
              db.exerciseSets,
              db.exerciseSets.sessionId.equalsExp(db.workoutSessions.id),
            ),
            leftOuterJoin(
              db.exerciseLibraryTable,
              db.exerciseLibraryTable.id.equalsExp(db.exerciseSets.exerciseId) |
                  db.exerciseLibraryTable.remoteId.equalsExp(
                    db.exerciseSets.exerciseId,
                  ) |
                  db.exerciseLibraryTable.externalId.equalsExp(
                    db.exerciseSets.exerciseId,
                  ),
            ),
          ])
          ..where(
            userFilter &
                completedFilter &
                templateFilter &
                setCompletedFilter &
                setWeightFilter,
          )
          ..orderBy([
            OrderingTerm(
              expression: db.workoutSessions.startedAt,
              mode: OrderingMode.asc,
            ),
          ]);

    return query.watch().map((rows) {
      final Map<String, _ExerciseAccumulator> exercisesMap = {};

      for (final row in rows) {
        final session = row.readTable(db.workoutSessions);
        final set = row.readTable(db.exerciseSets);
        final library = row.readTableOrNull(db.exerciseLibraryTable);

        final canonicalId = library?.id ?? set.exerciseId;
        final name = library?.name ?? 'Exercício (${set.exerciseId})';

        final musclesRaw = library?.primaryMuscles;
        final primaryMuscles =
            musclesRaw != null && musclesRaw.trim().isNotEmpty
            ? musclesRaw
                  .split(',')
                  .map((m) => m.trim().toLowerCase())
                  .where((m) => m.isNotEmpty)
                  .toList()
            : <String>[];

        final weight = set.weightKg ?? 0.0;
        if (weight <= 0) continue;

        final acc = exercisesMap.putIfAbsent(
          canonicalId,
          () => _ExerciseAccumulator(
            id: canonicalId,
            name: name,
            primaryMuscles: primaryMuscles,
          ),
        );

        final currentMax = acc.sessionMaxLoads[session.id];
        if (currentMax == null || weight > currentMax.maxWeight) {
          acc.sessionMaxLoads[session.id] = (
            date: session.startedAt,
            maxWeight: weight,
          );
        }
      }

      final List<ExerciseProgressItem> items = [];

      for (final acc in exercisesMap.values) {
        final sessions = acc.sessionMaxLoads.values.toList()
          ..sort((a, b) => a.date.compareTo(b.date));

        if (sessions.isEmpty) continue;

        final lastSession = sessions.last;
        final lastWeightKg = lastSession.maxWeight;
        final lastSessionDate = lastSession.date;

        final double? previousWeightKg;
        final WeightVariationType variation;

        if (sessions.length == 1) {
          previousWeightKg = null;
          variation = WeightVariationType.none;
        } else {
          final previousSession = sessions[sessions.length - 2];
          previousWeightKg = previousSession.maxWeight;
          final diff = lastWeightKg - previousWeightKg;
          if (diff > 0.0001) {
            variation = WeightVariationType.up;
          } else if (diff < -0.0001) {
            variation = WeightVariationType.down;
          } else {
            variation = WeightVariationType.stable;
          }
        }

        items.add(
          ExerciseProgressItem(
            exerciseId: acc.id,
            name: acc.name,
            primaryMuscles: acc.primaryMuscles,
            lastWeightKg: lastWeightKg,
            previousWeightKg: previousWeightKg,
            variation: variation,
            lastSessionDate: lastSessionDate,
          ),
        );
      }

      items.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      return items;
    });
  }

  @override
  Stream<List<UserExerciseSummary>> watchUserExercisesWithLogs(String userId) {
    final query =
        db.select(db.workoutSessions).join([
          innerJoin(
            db.exerciseSets,
            db.exerciseSets.sessionId.equalsExp(db.workoutSessions.id),
          ),
          leftOuterJoin(
            db.exerciseLibraryTable,
            db.exerciseLibraryTable.id.equalsExp(db.exerciseSets.exerciseId) |
                db.exerciseLibraryTable.remoteId.equalsExp(
                  db.exerciseSets.exerciseId,
                ) |
                db.exerciseLibraryTable.externalId.equalsExp(
                  db.exerciseSets.exerciseId,
                ),
          ),
        ])..where(
          db.workoutSessions.userId.equals(userId) &
              db.exerciseSets.completed.equals(true) &
              db.exerciseSets.weightKg.isNotNull() &
              db.exerciseSets.weightKg.isBiggerThanValue(0.0),
        );

    return query.watch().map((rows) {
      final Map<String, UserExerciseSummary> exercisesMap = {};

      for (final row in rows) {
        final set = row.readTable(db.exerciseSets);
        final library = row.readTableOrNull(db.exerciseLibraryTable);

        final canonicalId = library?.id ?? set.exerciseId;

        if (!exercisesMap.containsKey(canonicalId)) {
          final name = library?.name ?? 'Exercício (${set.exerciseId})';
          exercisesMap[canonicalId] = UserExerciseSummary(
            exerciseId: canonicalId,
            name: name,
          );
        }
      }

      final list = exercisesMap.values.toList();
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    });
  }

  @override
  Stream<List<ExerciseLoadPoint>> watchExerciseLoadProgression({
    required String userId,
    required String exerciseId,
  }) {
    final query =
        db.select(db.workoutSessions).join([
            innerJoin(
              db.exerciseSets,
              db.exerciseSets.sessionId.equalsExp(db.workoutSessions.id),
            ),
            leftOuterJoin(
              db.exerciseLibraryTable,
              db.exerciseLibraryTable.id.equalsExp(db.exerciseSets.exerciseId) |
                  db.exerciseLibraryTable.remoteId.equalsExp(
                    db.exerciseSets.exerciseId,
                  ) |
                  db.exerciseLibraryTable.externalId.equalsExp(
                    db.exerciseSets.exerciseId,
                  ),
            ),
          ])
          ..where(
            db.workoutSessions.userId.equals(userId) &
                db.exerciseSets.completed.equals(true) &
                db.exerciseSets.weightKg.isNotNull(),
          )
          ..orderBy([
            OrderingTerm(
              expression: db.workoutSessions.startedAt,
              mode: OrderingMode.asc,
            ),
          ]);

    return query.watch().map((rows) {
      final Map<String, ({DateTime date, double maxWeight})> sessionLoads = {};

      for (final row in rows) {
        final session = row.readTable(db.workoutSessions);
        final set = row.readTable(db.exerciseSets);
        final library = row.readTableOrNull(db.exerciseLibraryTable);

        final matches =
            set.exerciseId == exerciseId ||
            (library != null &&
                (library.id == exerciseId ||
                    library.remoteId == exerciseId ||
                    library.externalId == exerciseId));

        if (!matches) continue;

        final weight = set.weightKg ?? 0.0;
        if (weight <= 0) continue;

        final current = sessionLoads[session.id];
        if (current == null || weight > current.maxWeight) {
          sessionLoads[session.id] = (
            date: session.startedAt,
            maxWeight: weight,
          );
        }
      }

      final points = sessionLoads.entries.map((entry) {
        return ExerciseLoadPoint(
          sessionId: entry.key,
          date: entry.value.date,
          maxWeightKg: entry.value.maxWeight,
        );
      }).toList();

      points.sort((a, b) => a.date.compareTo(b.date));
      return points;
    });
  }

  @override
  Future<void> seedDemoData(String userId) async {
    if (!kDebugMode) return;

    final now = _now();

    var exercises = await (db.select(db.exerciseLibraryTable)..limit(2)).get();
    if (exercises.isEmpty) {
      final benchId = 'demo-ex-bench';
      final squatId = 'demo-ex-squat';

      await db.batch((batch) {
        batch.insertAll(db.exerciseLibraryTable, [
          ExerciseLibraryTableCompanion.insert(
            id: benchId,
            remoteId: Value(benchId),
            externalId: 'Barbell_Bench_Press',
            name: 'Supino Reto com Barra',
            primaryMuscles: const Value('chest'),
            category: const Value('strength'),
            synced: const Value(false),
            updatedAt: now,
          ),
          ExerciseLibraryTableCompanion.insert(
            id: squatId,
            remoteId: Value(squatId),
            externalId: 'Barbell_Squat',
            name: 'Agachamento Livre com Barra',
            primaryMuscles: const Value('quadriceps'),
            category: const Value('strength'),
            synced: const Value(false),
            updatedAt: now,
          ),
        ], mode: InsertMode.insertOrIgnore);
      });

      exercises = await (db.select(db.exerciseLibraryTable)..limit(2)).get();
    }

    final ex1 = exercises.isNotEmpty ? exercises[0] : null;
    final ex2 = exercises.length > 1 ? exercises[1] : null;

    if (ex1 == null) return;

    await db.transaction(() async {
      // Garante template demo para visualização de ficha
      await db
          .into(db.workoutTemplates)
          .insert(
            WorkoutTemplatesCompanion.insert(
              id: demoTemplateId,
              userId: userId,
              name: 'Treino A (Demonstração)',
              description: const Value('Ficha de demonstração com histórico'),
              synced: const Value(false),
              updatedAt: now,
            ),
            mode: InsertMode.insertOrReplace,
          );

      final sessionDates = [
        now.subtract(const Duration(days: 12)),
        now.subtract(const Duration(days: 8)),
        now.subtract(const Duration(days: 4)),
        now.subtract(const Duration(days: 1)),
      ];

      final ex1Progression = [
        [
          (weight: 50.0, reps: 10, completed: true),
          (weight: 52.5, reps: 8, completed: true),
          (weight: 55.0, reps: 6, completed: false),
        ],
        [
          (weight: 52.5, reps: 10, completed: true),
          (weight: 55.0, reps: 8, completed: true),
        ],
        [
          (weight: 55.0, reps: 10, completed: true),
          (weight: 57.5, reps: 8, completed: true),
        ],
        [
          (weight: 57.5, reps: 10, completed: true),
          (weight: 60.0, reps: 8, completed: true),
        ],
      ];

      final ex2Progression = [
        [
          (weight: 70.0, reps: 10, completed: true),
          (weight: 75.0, reps: 8, completed: true),
        ],
        [
          (weight: 75.0, reps: 10, completed: true),
          (weight: 80.0, reps: 8, completed: true),
        ],
        [
          (weight: 80.0, reps: 8, completed: true),
          (weight: 82.5, reps: 8, completed: true),
        ],
        [
          (weight: 85.0, reps: 8, completed: true),
          (weight: 90.0, reps: 6, completed: true),
        ],
      ];

      for (var i = 0; i < sessionDates.length; i++) {
        final sessionId = _generateUuid();
        final startedAt = sessionDates[i];
        final completedAt = startedAt.add(const Duration(minutes: 50));

        // Calcula volume da sessão
        double sessionVolume = 0.0;
        for (final s in ex1Progression[i]) {
          if (s.completed) sessionVolume += s.weight * s.reps;
        }
        if (ex2 != null) {
          for (final s in ex2Progression[i]) {
            if (s.completed) sessionVolume += s.weight * s.reps;
          }
        }

        await db
            .into(db.workoutSessions)
            .insert(
              WorkoutSessionsCompanion.insert(
                id: sessionId,
                userId: userId,
                templateId: const Value(demoTemplateId),
                startedAt: startedAt,
                completedAt: Value(completedAt),
                totalVolumeKg: Value(sessionVolume),
                notes: const Value(demoNotesMarker),
                synced: const Value(false),
                updatedAt: startedAt,
              ),
            );

        final sets1 = ex1Progression[i];
        for (var s = 0; s < sets1.length; s++) {
          final setInfo = sets1[s];
          await db
              .into(db.exerciseSets)
              .insert(
                ExerciseSetsCompanion.insert(
                  id: _generateUuid(),
                  sessionId: sessionId,
                  exerciseId: ex1.id,
                  setNumber: s + 1,
                  weightKg: Value(setInfo.weight),
                  reps: Value(setInfo.reps),
                  completed: Value(setInfo.completed),
                  synced: const Value(false),
                  createdAt: startedAt.add(Duration(minutes: s * 3)),
                  updatedAt: startedAt.add(Duration(minutes: s * 3)),
                ),
              );
        }

        if (ex2 != null) {
          final sets2 = ex2Progression[i];
          for (var s = 0; s < sets2.length; s++) {
            final setInfo = sets2[s];
            await db
                .into(db.exerciseSets)
                .insert(
                  ExerciseSetsCompanion.insert(
                    id: _generateUuid(),
                    sessionId: sessionId,
                    exerciseId: ex2.id,
                    setNumber: s + 1,
                    weightKg: Value(setInfo.weight),
                    reps: Value(setInfo.reps),
                    completed: Value(setInfo.completed),
                    synced: const Value(false),
                    createdAt: startedAt.add(Duration(minutes: 15 + s * 3)),
                    updatedAt: startedAt.add(Duration(minutes: 15 + s * 3)),
                  ),
                );
          }
        }
      }
    });
  }

  @override
  Future<void> clearDemoData(String userId) async {
    if (!kDebugMode) return;

    await db.transaction(() async {
      final demoSessions =
          await (db.select(db.workoutSessions)..where(
                (t) =>
                    t.userId.equals(userId) & t.notes.equals(demoNotesMarker),
              ))
              .get();

      final sessionIds = demoSessions.map((s) => s.id).toList();

      if (sessionIds.isNotEmpty) {
        await (db.delete(
          db.exerciseSets,
        )..where((t) => t.sessionId.isIn(sessionIds))).go();

        await (db.delete(
          db.workoutSessions,
        )..where((t) => t.id.isIn(sessionIds))).go();
      }

      await (db.delete(
        db.workoutTemplates,
      )..where((t) => t.id.equals(demoTemplateId))).go();
    });
  }

  @override
  Stream<bool> watchHasDemoData(String userId) {
    return (db.select(db.workoutSessions)..where(
          (t) => t.userId.equals(userId) & t.notes.equals(demoNotesMarker),
        ))
        .watch()
        .map((rows) => rows.isNotEmpty);
  }

  @override
  Stream<MonthlyWorkoutSummary> watchMonthlySummary(
    String userId,
    DateTime month,
  ) {
    final monthStart = firstDayOfMonth(month);
    final nextMonthStart = DateTime(monthStart.year, monthStart.month + 1, 1);

    final query = db.select(db.workoutSessions)
      ..where(
        (tbl) =>
            tbl.userId.equals(userId) &
            tbl.completedAt.isNotNull() &
            tbl.completedAt.isBiggerOrEqualValue(monthStart) &
            tbl.completedAt.isSmallerThanValue(nextMonthStart),
      );

    return query.watch().map((sessions) {
      final trainedDays = <DateTime>{};
      var workoutCount = 0;
      var totalVolumeKg = 0.0;

      for (final session in sessions) {
        final completedAt = session.completedAt;
        if (completedAt == null) continue;

        final day = normalizeDay(completedAt);
        if (day.year != monthStart.year || day.month != monthStart.month) {
          continue;
        }

        trainedDays.add(day);
        workoutCount++;
        totalVolumeKg += session.totalVolumeKg ?? 0;
      }

      return MonthlyWorkoutSummary(
        month: monthStart,
        trainedDays: trainedDays,
        workoutCount: workoutCount,
        totalVolumeKg: totalVolumeKg,
      );
    });
  }

  @override
  Stream<Set<DateTime>> watchTrainedDays(String userId) {
    final query = db.select(db.workoutSessions)
      ..where((tbl) => tbl.userId.equals(userId) & tbl.completedAt.isNotNull());

    return query.watch().map(
      (sessions) =>
          sessions.map((session) => normalizeDay(session.completedAt!)).toSet(),
    );
  }

  @override
  Stream<Set<DateTime>> watchWaterGoalDays(String userId, int dailyGoalMl) {
    final query = db.select(db.waterIntake)
      ..where((tbl) => tbl.userId.equals(userId));

    return query.watch().map((entries) {
      final totalsByDay = <String, int>{};

      for (final entry in entries) {
        final dayKey = entry.date.isNotEmpty
            ? entry.date
            : _localDateKey(entry.recordedAt);
        totalsByDay[dayKey] = (totalsByDay[dayKey] ?? 0) + entry.amountMl;
      }

      final goalDays = <DateTime>{};
      totalsByDay.forEach((dayKey, totalMl) {
        if (totalMl < dailyGoalMl) return;
        final day = _parseLocalDate(dayKey);
        if (day != null) goalDays.add(day);
      });

      return goalDays;
    });
  }

  static String _localDateKey(DateTime date) {
    final local = date.toLocal();
    final year = local.year.toString().padLeft(4, '0');
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  static DateTime? _parseLocalDate(String value) {
    final parts = value.split('-');
    if (parts.length != 3) return null;

    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return null;

    return DateTime(year, month, day);
  }

  static String _generateUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20, 32)}';
  }
}

class _ExerciseAccumulator {
  final String id;
  final String name;
  final List<String> primaryMuscles;
  final Map<String, ({DateTime date, double maxWeight})> sessionMaxLoads = {};

  _ExerciseAccumulator({
    required this.id,
    required this.name,
    required this.primaryMuscles,
  });
}
