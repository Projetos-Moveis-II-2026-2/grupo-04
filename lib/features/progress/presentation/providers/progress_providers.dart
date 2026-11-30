import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:olimpus/core/providers.dart';
import 'package:olimpus/features/auth/presentation/providers/auth_providers.dart';
import 'package:olimpus/features/exercise/presentation/utils/exercise_labels.dart';
import 'package:olimpus/features/water/presentation/providers/water_providers.dart';

import '../../data/repositories/progress_repository_impl.dart';
import '../../domain/entities/exercise_load_point.dart';
import '../../domain/entities/exercise_progress_item.dart';
import '../../domain/entities/monthly_workout_summary.dart';
import '../../domain/entities/streak.dart';
import '../../domain/entities/workout_progress_template.dart';
import '../../domain/entities/workout_volume_point.dart';
import '../../domain/repositories/i_progress_repository.dart';
import '../../domain/usecases/calculate_streak.dart';
import '../../domain/utils/calendar_utils.dart';

/// Provider do repositório de progresso.
final progressRepositoryProvider = Provider<IProgressRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return ProgressRepositoryImpl(db: db);
});

// ─────────────────────────────────────────────────────────────────────────────
// Visão por Treino (Fichas e Seleção)
// ─────────────────────────────────────────────────────────────────────────────

/// Stream reativo com as fichas existentes que possuem sessões concluídas pelo usuário,
/// ordenadas da mais recentemente treinada para a mais antiga.
final templatesWithCompletedSessionsProvider =
    StreamProvider<List<WorkoutProgressTemplate>>((ref) {
      final user = ref.watch(currentUserProvider);
      if (user == null) return Stream.value(const []);

      final repo = ref.watch(progressRepositoryProvider);
      return repo.watchTemplatesWithCompletedSessions(user.id);
    });

/// Notifier que gerencia a seleção do filtro de treino.
///
/// Estado:
/// - `null`: modo "Todos"
/// - `<templateId>`: id da ficha selecionada
///
/// Seleção inicial: a ficha treinada mais recentemente (primeiro item de [templatesWithCompletedSessionsProvider]).
/// Caso não haja nenhuma ficha com sessões concluídas, inicia em "Todos" (`null`).
class SelectedWorkoutFilterNotifier extends Notifier<String?> {
  bool _hasUserOverridden = false;

  @override
  String? build() {
    final templatesAsync = ref.watch(templatesWithCompletedSessionsProvider);
    final templates = templatesAsync.value ?? const [];

    if (!_hasUserOverridden) {
      // Seleção inicial: ficha mais recentemente treinada (ou null caso não haja fichas)
      return templates.firstOrNull?.id;
    }

    // Se o usuário já escolheu e a ficha ainda existe na lista, mantém
    if (state != null && !templates.any((t) => t.id == state)) {
      // Se a ficha foi excluída ou deixou de existir, faz fallback para a mais recente ou Todos
      return templates.firstOrNull?.id;
    }

    return state;
  }

  /// Seleciona uma ficha específica ou `null` para "Todos".
  void select(String? templateId) {
    _hasUserOverridden = true;
    state = templateId;

    // Regra da issue: ao trocar de ficha, o filtro de músculo volta para "Todos"
    ref.read(selectedMuscleGroupFilterProvider.notifier).reset();
    // Limpa a busca por nome
    ref.read(exerciseSearchQueryProvider.notifier).clear();
  }
}

final selectedWorkoutFilterProvider =
    NotifierProvider<SelectedWorkoutFilterNotifier, String?>(
      SelectedWorkoutFilterNotifier.new,
    );

/// Stream reativo com o volume total (`total_volume_kg`) por sessão concluída da ficha selecionada.
///
/// Retorna lista vazia caso o modo "Todos" (`null`) esteja ativo.
final selectedTemplateVolumeProgressionProvider =
    StreamProvider<List<WorkoutVolumePoint>>((ref) {
      final user = ref.watch(currentUserProvider);
      final templateId = ref.watch(selectedWorkoutFilterProvider);

      if (user == null || templateId == null) {
        return Stream.value(const []);
      }

      final repo = ref.watch(progressRepositoryProvider);
      return repo.watchTemplateVolumeProgression(
        userId: user.id,
        templateId: templateId,
      );
    });

// ─────────────────────────────────────────────────────────────────────────────
// Lista e Filtros de Exercícios
// ─────────────────────────────────────────────────────────────────────────────

/// Stream reativo com os exercícios da visão atual (da ficha selecionada ou de "Todos"),
/// considerando apenas séries concluídas com carga.
final exercisesProgressForSelectedWorkoutProvider =
    StreamProvider<List<ExerciseProgressItem>>((ref) {
      final user = ref.watch(currentUserProvider);
      final templateId = ref.watch(selectedWorkoutFilterProvider);

      if (user == null) {
        return Stream.value(const []);
      }

      final repo = ref.watch(progressRepositoryProvider);
      return repo.watchExercisesProgress(
        userId: user.id,
        templateId: templateId,
      );
    });

/// Grupos musculares presentes na lista atual de exercícios.
///
/// Derivados de [muscleGroupTranslation], usando apenas `primaryMuscles`.
/// Apenas grupos que possuem pelo menos um exercício na lista atual aparecem.
final availableMuscleGroupsForWorkoutProvider = Provider<List<String>>((ref) {
  final exercisesAsync = ref.watch(exercisesProgressForSelectedWorkoutProvider);
  final exercises = exercisesAsync.value ?? const [];

  if (exercises.isEmpty) return const [];

  final presentGroups = <String>[];

  // Percorre as chaves na ordem canônica de muscleGroupTranslation
  for (final entry in muscleGroupTranslation.entries) {
    final groupName = entry.key;
    final muscleKeys = entry.value;

    final hasMatchingExercise = exercises.any((ex) {
      return ex.primaryMuscles.any((m) => muscleKeys.contains(m.toLowerCase()));
    });

    if (hasMatchingExercise) {
      presentGroups.add(groupName);
    }
  }

  return presentGroups;
});

/// Notifier do grupo muscular selecionado (`null` representa "Todos").
class SelectedMuscleGroupFilterNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? group) {
    state = group;
  }

  void reset() {
    state = null;
  }
}

final selectedMuscleGroupFilterProvider =
    NotifierProvider<SelectedMuscleGroupFilterNotifier, String?>(
      SelectedMuscleGroupFilterNotifier.new,
    );

/// Filtro efetivo de grupo muscular.
///
/// Retorna o grupo selecionado pelo usuário se ainda estiver presente em [availableMuscleGroupsForWorkoutProvider].
/// Se o grupo deixar de existir na lista atual (ex.: após exclusão de ficha ou mudança de contexto sem chamar `select()`),
/// faz fallback para `null` ("Todos").
final effectiveMuscleGroupFilterProvider = Provider<String?>((ref) {
  final selected = ref.watch(selectedMuscleGroupFilterProvider);
  if (selected == null || selected == 'Todos') return null;

  final available = ref.watch(availableMuscleGroupsForWorkoutProvider);
  if (!available.contains(selected)) {
    return null;
  }
  return selected;
});

/// Notifier do texto de busca por nome (ativo em "Todos").
class ExerciseSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String query) {
    state = query;
  }

  void clear() {
    state = '';
  }
}

final exerciseSearchQueryProvider =
    NotifierProvider<ExerciseSearchQueryNotifier, String>(
      ExerciseSearchQueryNotifier.new,
    );

/// Lista final filtrada de exercícios (aplicando filtro de músculo e busca por nome).
final filteredExercisesProgressProvider =
    Provider<AsyncValue<List<ExerciseProgressItem>>>((ref) {
      final exercisesAsync = ref.watch(
        exercisesProgressForSelectedWorkoutProvider,
      );
      final selectedMuscle = ref.watch(effectiveMuscleGroupFilterProvider);
      final searchQuery = ref
          .watch(exerciseSearchQueryProvider)
          .trim()
          .toLowerCase();

      return exercisesAsync.whenData((exercises) {
        return exercises.where((ex) {
          // 1. Filtro por músculo
          if (selectedMuscle != null && selectedMuscle != 'Todos') {
            final validMuscles =
                muscleGroupTranslation[selectedMuscle] ?? const [];
            final matchesMuscle = ex.primaryMuscles.any(
              (m) => validMuscles.contains(m.toLowerCase()),
            );
            if (!matchesMuscle) return false;
          }

          // 2. Filtro de busca por nome
          if (searchQuery.isNotEmpty) {
            final matchesSearch = ex.name.toLowerCase().contains(searchQuery);
            if (!matchesSearch) return false;
          }

          return true;
        }).toList();
      });
    });

// ─────────────────────────────────────────────────────────────────────────────
// Detalhe do Exercício (Curva completa e Histórico)
// ─────────────────────────────────────────────────────────────────────────────

/// Stream reativo com a progressão completa de carga do exercício (todas as sessões).
final exerciseDetailProgressionProvider =
    StreamProvider.family<List<ExerciseLoadPoint>, String>((ref, exerciseId) {
      final user = ref.watch(currentUserProvider);
      if (user == null) return Stream.value(const []);

      final repo = ref.watch(progressRepositoryProvider);
      return repo.watchExerciseLoadProgression(
        userId: user.id,
        exerciseId: exerciseId,
      );
    });

/// Busca o nome do exercício para a tela de detalhes.
final exerciseNameProvider = FutureProvider.family<String, String>((
  ref,
  exerciseId,
) async {
  final db = ref.watch(appDatabaseProvider);
  final row =
      await (db.select(db.exerciseLibraryTable)..where(
            (tbl) =>
                tbl.id.equals(exerciseId) |
                tbl.remoteId.equals(exerciseId) |
                tbl.externalId.equals(exerciseId),
          ))
          .getSingleOrNull();

  if (row != null) {
    return row.name;
  }

  // Fallback: busca da lista de progresso se disponível
  final currentExercises =
      ref.read(exercisesProgressForSelectedWorkoutProvider).value ?? const [];
  final match = currentExercises
      .where((e) => e.exerciseId == exerciseId)
      .firstOrNull;
  if (match != null) {
    return match.name;
  }

  return 'Exercício';
});

// ─────────────────────────────────────────────────────────────────────────────
// Providers Globais
// ─────────────────────────────────────────────────────────────────────────────

/// Stream reativo que indica se o usuário possui dados gerados pelo seeder de demonstração.
final hasDemoDataProgressionProvider = StreamProvider<bool>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(false);

  final repo = ref.watch(progressRepositoryProvider);
  return repo.watchHasDemoData(user.id);
});

/// Fornece a data/hora atual para os cálculos de streak.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Mês selecionado no calendário de treinos (sempre o primeiro dia do mês).
class SelectedMonthNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => firstDayOfMonth(DateTime.now());

  void previous() {
    state = DateTime(state.year, state.month - 1, 1);
  }

  void next() {
    final nextMonth = DateTime(state.year, state.month + 1, 1);
    final currentMonth = firstDayOfMonth(DateTime.now());
    if (nextMonth.isAfter(currentMonth)) return;
    state = nextMonth;
  }
}

final selectedMonthProvider = NotifierProvider<SelectedMonthNotifier, DateTime>(
  SelectedMonthNotifier.new,
);

/// Stream reativo com o resumo dos treinos do mês selecionado.
final monthlyWorkoutSummaryProvider = StreamProvider<MonthlyWorkoutSummary>((
  ref,
) {
  final user = ref.watch(currentUserProvider);
  final month = ref.watch(selectedMonthProvider);
  final repository = ref.watch(progressRepositoryProvider);

  if (user == null) {
    return Stream.value(
      MonthlyWorkoutSummary(
        month: firstDayOfMonth(month),
        trainedDays: const <DateTime>{},
        workoutCount: 0,
        totalVolumeKg: 0,
      ),
    );
  }

  return repository.watchMonthlySummary(user.id, month);
});

/// Streak de treinos do usuário autenticado.
final workoutStreakProvider = StreamProvider<Streak>((ref) {
  final user = ref.watch(currentUserProvider);
  final now = ref.watch(clockProvider);

  if (user == null) {
    return Stream.value(const Streak(current: 0, best: 0));
  }

  return ref
      .watch(progressRepositoryProvider)
      .watchTrainedDays(user.id)
      .map((days) => calculateStreak(days, today: now()));
});

/// Streak de hidratação do usuário autenticado.
final waterStreakProvider = StreamProvider<Streak>((ref) {
  final user = ref.watch(currentUserProvider);

  if (user == null) {
    return Stream.value(const Streak(current: 0, best: 0));
  }

  final now = ref.watch(clockProvider);
  final dailyGoalMl = ref.watch(dailyWaterGoalProvider);

  return ref
      .watch(progressRepositoryProvider)
      .watchWaterGoalDays(user.id, dailyGoalMl)
      .map((days) => calculateStreak(days, today: now()));
});
