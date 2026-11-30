import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:olimpus/core/widgets/app_error_widget.dart';

import '../providers/progress_providers.dart';
import '../widgets/exercise_load_chart.dart';
import '../widgets/progress_skeletons.dart';
import '../widgets/session_history_list.dart';

/// Tela de detalhe da evolução de carga de um exercício específico.
///
/// Apresenta o gráfico de linha de carga máxima por sessão e o histórico
/// completo de sessões onde o exercício foi executado pelo usuário.
/// Considera todas as sessões do usuário (com ou sem ficha).
class ExerciseProgressDetailPage extends ConsumerWidget {
  const ExerciseProgressDetailPage({
    super.key,
    required this.exerciseId,
    this.initialExerciseName,
  });

  final String exerciseId;
  final String? initialExerciseName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final progressionAsync = ref.watch(
      exerciseDetailProgressionProvider(exerciseId),
    );
    final nameAsync = ref.watch(exerciseNameProvider(exerciseId));
    final exerciseName = initialExerciseName ?? nameAsync.value ?? 'Exercício';

    return Scaffold(
      appBar: AppBar(
        title: Text(exerciseName, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: progressionAsync.when(
        loading: () => const ExerciseDetailSkeleton(),
        error: (error, stackTrace) => AppErrorWidget(
          error: error,
          stackTrace: stackTrace,
          onRetry: () =>
              ref.invalidate(exerciseDetailProgressionProvider(exerciseId)),
        ),
        data: (points) {
          if (points.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.fitness_center_outlined,
                      size: 64,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Nenhum dado de carga registrado',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Complete séries com carga neste exercício para acompanhar a sua evolução.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 20.0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Gráfico de evolução de carga máxima por sessão
                ExerciseLoadChart(exerciseName: exerciseName, points: points),
                const SizedBox(height: 20),

                // Lista detalhada com histórico de sessões
                SessionHistoryList(points: points),
              ],
            ),
          );
        },
      ),
    );
  }
}
