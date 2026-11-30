import '../entities/exercise_load_point.dart';
import '../entities/exercise_progress_item.dart';
import '../entities/monthly_workout_summary.dart';
import '../entities/user_exercise_summary.dart';
import '../entities/workout_progress_template.dart';
import '../entities/workout_volume_point.dart';

/// Contrato para o repositório de progresso e evolução de cargas.
abstract interface class IProgressRepository {
  /// Observa as fichas existentes que possuem sessões concluídas pelo [userId],
  /// ordenadas pela data da sessão mais recente decrescente.
  Stream<List<WorkoutProgressTemplate>> watchTemplatesWithCompletedSessions(
    String userId,
  );

  /// Observa a série temporal de volume total (`total_volume_kg`) por sessão concluída
  /// da ficha informada ([templateId]), ordenada cronologicamente por `startedAt`.
  Stream<List<WorkoutVolumePoint>> watchTemplateVolumeProgression({
    required String userId,
    required String templateId,
  });

  /// Observa a lista de exercícios com séries concluídas com carga (`completed == true`, `weightKg > 0`).
  ///
  /// Se [templateId] for informado, filtra apenas sessões concluídas dessa ficha.
  /// Se [templateId] for nulo, inclui todas as sessões concluídas do usuário ("Todos").
  /// Retorna os exercícios com nome, músculos primários, última carga máxima, carga anterior
  /// e tipo de variação.
  Stream<List<ExerciseProgressItem>> watchExercisesProgress({
    required String userId,
    String? templateId,
  });

  /// Observa a lista de exercícios que possuem séries registradas pelo usuário.
  /// Mapeia o ID do exercício para seu nome na biblioteca local (exercise_library).
  Stream<List<UserExerciseSummary>> watchUserExercisesWithLogs(String userId);

  /// Observa a série temporal de carga máxima por sessão de um exercício específico,
  /// ordenada cronologicamente por `WorkoutSession.startedAt`.
  ///
  /// Considera exclusivamente séries marcadas como `ExerciseSet.completed` == true
  /// e com `ExerciseSet.weightKg` preenchido (> 0).
  Stream<List<ExerciseLoadPoint>> watchExerciseLoadProgression({
    required String userId,
    required String exerciseId,
  });

  /// Insere dados fictícios de treino para demonstração rápida (somente em modo debug).
  ///
  /// Insere com synced = false sem enfileirar na SyncQueue para não poluir o Supabase.
  Future<void> seedDemoData(String userId);

  /// Limpa todos os dados de treino marcados como demonstração (notes = 'seed-demo') do usuário.
  Future<void> clearDemoData(String userId);

  /// Observa se o usuário possui dados de demonstração salvos localmente.
  Stream<bool> watchHasDemoData(String userId);

  /// Observa o resumo dos treinos concluídos no [month] (fuso local)
  /// para o usuário informado.
  Stream<MonthlyWorkoutSummary> watchMonthlySummary(
    String userId,
    DateTime month,
  );

  /// Observa os dias com pelo menos um treino concluído pelo [userId].
  ///
  /// Cada data é normalizada para 00:00 no fuso local e o stream reage a
  /// novas sessões ou alterações de conclusão.
  Stream<Set<DateTime>> watchTrainedDays(String userId);

  /// Observa os dias em que a soma de água consumida pelo [userId] atingiu
  /// [dailyGoalMl].
  ///
  /// O agrupamento usa a coluna `date` (`yyyy-MM-dd`) de `water_intake`,
  /// normalizando cada dia para 00:00 no fuso local.
  Stream<Set<DateTime>> watchWaterGoalDays(String userId, int dailyGoalMl);
}
