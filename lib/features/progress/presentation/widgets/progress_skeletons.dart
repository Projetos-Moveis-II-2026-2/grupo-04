import 'package:flutter/material.dart';
import 'package:olimpus/core/widgets/skeleton.dart';

/// Skeleton do gráfico de evolução de carga máxima (altura total 260).
class ExerciseLoadChartSkeleton extends StatelessWidget {
  const ExerciseLoadChartSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SkeletonWrapper(
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
        ),
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.35,
        ),
        child: SizedBox(
          height: 260,
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Skeleton(width: 140, height: 16),
                        SizedBox(height: 6),
                        Skeleton(width: 180, height: 12),
                      ],
                    ),
                    Skeleton(
                      width: 72,
                      height: 28,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: const [
                    Skeleton(width: 50, height: 24),
                    SizedBox(width: 16),
                    Skeleton(width: 50, height: 24),
                    SizedBox(width: 16),
                    Skeleton(width: 50, height: 24),
                  ],
                ),
                const SizedBox(height: 20),
                Expanded(
                  child: Skeleton(borderRadius: BorderRadius.circular(12)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Skeleton do gráfico de volume total por sessão (altura total 240).
class WorkoutVolumeChartSkeleton extends StatelessWidget {
  const WorkoutVolumeChartSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SkeletonWrapper(
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
        ),
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.35,
        ),
        child: SizedBox(
          height: 240,
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Skeleton(width: 140, height: 16),
                        SizedBox(height: 6),
                        Skeleton(width: 100, height: 12),
                      ],
                    ),
                    Skeleton(
                      width: 80,
                      height: 28,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: const [
                    Skeleton(width: 60, height: 24),
                    SizedBox(width: 16),
                    Skeleton(width: 50, height: 24),
                    SizedBox(width: 16),
                    Skeleton(width: 60, height: 24),
                  ],
                ),
                const SizedBox(height: 20),
                Expanded(
                  child: Skeleton(borderRadius: BorderRadius.circular(12)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Skeleton de um card de exercício na lista.
class ExerciseProgressTileSkeleton extends StatelessWidget {
  const ExerciseProgressTileSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Skeleton(height: 72, borderRadius: BorderRadius.circular(16)),
    );
  }
}

/// Skeleton completo da [ProgressPage] durante o carregamento inicial.
class ProgressPageSkeleton extends StatelessWidget {
  const ProgressPageSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonWrapper(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Streak Section
            Skeleton(height: 84, borderRadius: BorderRadius.circular(20)),
            const SizedBox(height: 16),

            // Monthly Calendar Section
            Skeleton(height: 210, borderRadius: BorderRadius.circular(20)),
            const SizedBox(height: 24),

            // Seletor de treinos (chips)
            Row(
              children: [
                Skeleton(
                  width: 80,
                  height: 32,
                  borderRadius: BorderRadius.circular(8),
                ),
                const SizedBox(width: 8),
                Skeleton(
                  width: 80,
                  height: 32,
                  borderRadius: BorderRadius.circular(8),
                ),
                const SizedBox(width: 8),
                Skeleton(
                  width: 60,
                  height: 32,
                  borderRadius: BorderRadius.circular(8),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Gráfico de volume
            const WorkoutVolumeChartSkeleton(),
            const SizedBox(height: 20),

            // Chips de músculo
            Row(
              children: [
                Skeleton(
                  width: 60,
                  height: 32,
                  borderRadius: BorderRadius.circular(8),
                ),
                const SizedBox(width: 8),
                Skeleton(
                  width: 65,
                  height: 32,
                  borderRadius: BorderRadius.circular(8),
                ),
                const SizedBox(width: 8),
                Skeleton(
                  width: 70,
                  height: 32,
                  borderRadius: BorderRadius.circular(8),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Lista de exercícios
            const ExerciseProgressTileSkeleton(),
            const ExerciseProgressTileSkeleton(),
            const ExerciseProgressTileSkeleton(),
          ],
        ),
      ),
    );
  }
}

/// Skeleton para a tela de detalhes de evolução do exercício.
class ExerciseDetailSkeleton extends StatelessWidget {
  const ExerciseDetailSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonWrapper(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Gráfico de evolução de carga
            const ExerciseLoadChartSkeleton(),
            const SizedBox(height: 20),

            // Histórico de sessões
            Skeleton(height: 160, borderRadius: BorderRadius.circular(20)),
          ],
        ),
      ),
    );
  }
}
