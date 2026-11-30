import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:olimpus/core/widgets/app_error_widget.dart';
import 'package:olimpus/features/auth/presentation/providers/auth_providers.dart';

import '../../domain/entities/workout_progress_template.dart';
import '../providers/progress_providers.dart';
import '../widgets/exercise_progress_tile.dart';
import '../widgets/exercise_search_field.dart';
import '../widgets/monthly_calendar_section.dart';
import '../widgets/muscle_filter_chips.dart';
import '../widgets/progress_skeletons.dart';
import '../widgets/streak_section.dart';
import '../widgets/workout_selector_bar.dart';
import '../widgets/workout_volume_chart.dart';

/// Página principal da aba de Progresso e Evolução de Treino e Cargas.
///
/// Apresenta os streaks, o calendário mensal e a nova visão de evolução por
/// treino com seletor de fichas/Todos, gráfico de volume por sessão, filtro
/// por grupos musculares e lista detalhada de exercícios com variação de carga.
class ProgressPage extends ConsumerWidget {
  const ProgressPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final legacyExercisesAsync = ref.watch(userExercisesWithProgressProvider);
    final templatesAsync = ref.watch(templatesWithCompletedSessionsProvider);
    final rawExercisesAsync = ref.watch(
      exercisesProgressForSelectedWorkoutProvider,
    );
    final hasDemoAsync = ref.watch(hasDemoDataProgressionProvider);
    final hasDemoData = hasDemoAsync.value ?? false;

    // Se a consulta legada/mockada emitir vazia, exibe o estado vazio imediatamente
    if (legacyExercisesAsync.hasValue && legacyExercisesAsync.value!.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Evolução')),
        body: _EmptyProgressView(
          onSeedDemo: kDebugMode && user != null
              ? () async {
                  await ref
                      .read(progressRepositoryProvider)
                      .seedDemoData(user.id);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Dados de demonstração gerados com sucesso!',
                        ),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                }
              : null,
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Evolução'),
        actions: [
          if (kDebugMode && user != null)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              tooltip: 'Opções de demonstração (debug)',
              onSelected: (value) async {
                final repo = ref.read(progressRepositoryProvider);
                final scaffoldMessenger = ScaffoldMessenger.of(context);

                if (value == 'seed') {
                  await repo.seedDemoData(user.id);
                  scaffoldMessenger.showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Dados de demonstração gerados com sucesso!',
                      ),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                } else if (value == 'clear') {
                  await repo.clearDemoData(user.id);
                  scaffoldMessenger.showSnackBar(
                    const SnackBar(
                      content: Text('Dados de demonstração removidos.'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'seed',
                  child: Row(
                    children: [
                      Icon(Icons.science_outlined, size: 20),
                      SizedBox(width: 12),
                      Text('Gerar dados de demonstração'),
                    ],
                  ),
                ),
                if (hasDemoData)
                  const PopupMenuItem(
                    value: 'clear',
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                          color: Colors.red,
                        ),
                        SizedBox(width: 12),
                        Text(
                          'Limpar dados de demonstração',
                          style: TextStyle(color: Colors.red),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
      body: templatesAsync.when(
        loading: () => const ProgressPageSkeleton(),
        error: (error, stackTrace) => AppErrorWidget(
          error: error,
          stackTrace: stackTrace,
          onRetry: () {
            ref.invalidate(templatesWithCompletedSessionsProvider);
            ref.invalidate(exercisesProgressForSelectedWorkoutProvider);
          },
        ),
        data: (templates) {
          return rawExercisesAsync.when(
            loading: () => const ProgressPageSkeleton(),
            error: (error, stackTrace) => AppErrorWidget(
              error: error,
              stackTrace: stackTrace,
              onRetry: () =>
                  ref.invalidate(exercisesProgressForSelectedWorkoutProvider),
            ),
            data: (rawExercises) {
              final selectedWorkoutFilter = ref.watch(
                selectedWorkoutFilterProvider,
              );

              // Se não há fichas com sessões e a consulta de exercícios está vazia em "Todos"
              if (templates.isEmpty &&
                  rawExercises.isEmpty &&
                  selectedWorkoutFilter == null) {
                return _EmptyProgressView(
                  onSeedDemo: kDebugMode && user != null
                      ? () async {
                          await ref
                              .read(progressRepositoryProvider)
                              .seedDemoData(user.id);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Dados de demonstração gerados com sucesso!',
                                ),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        }
                      : null,
                );
              }

              return _ProgressDataView(
                templates: templates,
                hasDemoData: hasDemoData,
                onClearDemo: kDebugMode && user != null
                    ? () async {
                        await ref
                            .read(progressRepositoryProvider)
                            .clearDemoData(user.id);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Dados de demonstração removidos.'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      }
                    : null,
              );
            },
          );
        },
      ),
    );
  }
}

/// Exibição quando ainda não há treinos ou séries concluídas com carga pelo usuário.
class _EmptyProgressView extends StatelessWidget {
  const _EmptyProgressView({this.onSeedDemo});

  final VoidCallback? onSeedDemo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: double.infinity, child: StreakSection()),
            const SizedBox(height: 16),
            const SizedBox(
              width: double.infinity,
              child: MonthlyCalendarSection(),
            ),
            const SizedBox(height: 32),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer.withValues(
                  alpha: 0.3,
                ),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.trending_up_rounded,
                size: 64,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Treine para ver sua evolução',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              'Complete séries nos seus treinos para acompanhar aqui a curva de carga máxima e o seu progresso ao longo do tempo.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 28),
            if (kDebugMode && onSeedDemo != null) ...[
              FilledButton.icon(
                icon: const Icon(Icons.science_outlined),
                label: const Text('Gerar dados de demonstração'),
                style: FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.secondary,
                  foregroundColor: theme.colorScheme.onSecondary,
                ),
                onPressed: onSeedDemo,
              ),
              const SizedBox(height: 16),
            ],
            FilledButton.tonalIcon(
              icon: const Icon(Icons.water_drop_rounded),
              label: const Text('Ver Consumo de Água'),
              onPressed: () => context.push('/water'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Exibição quando existem dados de treino e evolução disponíveis.
class _ProgressDataView extends ConsumerWidget {
  const _ProgressDataView({
    required this.templates,
    required this.hasDemoData,
    this.onClearDemo,
  });

  final List<WorkoutProgressTemplate> templates;
  final bool hasDemoData;
  final VoidCallback? onClearDemo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final selectedWorkoutId = ref.watch(selectedWorkoutFilterProvider);
    final volumeProgressionAsync = ref.watch(
      selectedTemplateVolumeProgressionProvider,
    );
    final availableMuscleGroups = ref.watch(
      availableMuscleGroupsForWorkoutProvider,
    );
    final selectedMuscleGroup = ref.watch(selectedMuscleGroupFilterProvider);
    final searchQuery = ref.watch(exerciseSearchQueryProvider);
    final filteredExercisesAsync = ref.watch(filteredExercisesProgressProvider);

    // Identifica o nome da ficha atualmente selecionada (caso não seja "Todos")
    final selectedTemplate = templates
        .where((t) => t.id == selectedWorkoutId)
        .firstOrNull;
    final isSpecificWorkoutSelected = selectedTemplate != null;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Banner de dados de demonstração em modo debug
          if (kDebugMode && hasDemoData && onClearDemo != null) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.tertiaryContainer.withValues(
                  alpha: 0.4,
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: theme.colorScheme.tertiary.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.science_outlined,
                    size: 20,
                    color: theme.colorScheme.tertiary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Modo demonstração ativo (dados locais de teste).',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onTertiaryContainer,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: onClearDemo,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: theme.colorScheme.error,
                    ),
                    child: const Text('Limpar'),
                  ),
                ],
              ),
            ),
          ],

          // Streak e Calendário
          const StreakSection(),
          const SizedBox(height: 16),
          const MonthlyCalendarSection(),
          const SizedBox(height: 24),

          // Seletor de Fichas e "Todos"
          Text(
            'Visão por treino',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          WorkoutSelectorBar(
            templates: templates,
            selectedTemplateId: selectedWorkoutId,
            onSelected: (templateId) {
              ref
                  .read(selectedWorkoutFilterProvider.notifier)
                  .select(templateId);
            },
          ),
          const SizedBox(height: 16),

          // Gráfico de Volume (só exibido quando uma ficha específica estiver selecionada)
          if (isSpecificWorkoutSelected) ...[
            volumeProgressionAsync.when(
              loading: () => const WorkoutVolumeChartSkeleton(),
              error: (error, stackTrace) => AppErrorWidget(
                error: error,
                stackTrace: stackTrace,
                onRetry: () =>
                    ref.invalidate(selectedTemplateVolumeProgressionProvider),
              ),
              data: (points) {
                if (points.isEmpty) {
                  return const SizedBox.shrink();
                }
                return WorkoutVolumeChart(
                  templateName: selectedTemplate.name,
                  points: points,
                );
              },
            ),
            const SizedBox(height: 20),
          ],

          // Busca por nome de exercício quando "Todos" estiver selecionado
          if (!isSpecificWorkoutSelected) ...[
            ExerciseSearchField(
              initialQuery: searchQuery,
              onChanged: (value) {
                ref.read(exerciseSearchQueryProvider.notifier).setQuery(value);
              },
            ),
            const SizedBox(height: 16),
          ],

          // Chips de filtro por grupo muscular
          if (availableMuscleGroups.isNotEmpty) ...[
            Text(
              'Músculos',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            MuscleFilterChips(
              availableGroups: availableMuscleGroups,
              selectedGroup: selectedMuscleGroup,
              onSelected: (group) {
                ref
                    .read(selectedMuscleGroupFilterProvider.notifier)
                    .select(group);
              },
            ),
            const SizedBox(height: 16),
          ],

          // Título da lista de exercícios
          Text(
            'Exercícios',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),

          // Lista de exercícios com última carga e variação
          filteredExercisesAsync.when(
            loading: () => Column(
              children: const [
                ExerciseProgressTileSkeleton(),
                ExerciseProgressTileSkeleton(),
                ExerciseProgressTileSkeleton(),
              ],
            ),
            error: (error, stackTrace) => AppErrorWidget(
              error: error,
              stackTrace: stackTrace,
              onRetry: () =>
                  ref.invalidate(exercisesProgressForSelectedWorkoutProvider),
            ),
            data: (exercises) {
              if (exercises.isEmpty) {
                return Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.3,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Column(
                      children: [
                        Icon(
                          Icons.search_off_rounded,
                          size: 36,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Nenhum exercício encontrado',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Não há exercícios com séries concluídas com carga correspondentes aos filtros selecionados.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return Column(
                children: exercises.map((item) {
                  return ExerciseProgressTile(
                    item: item,
                    onTap: () {
                      context.push(
                        '/progress/exercise/${item.exerciseId}?name=${Uri.encodeComponent(item.name)}',
                      );
                    },
                  );
                }).toList(),
              );
            },
          ),

          const SizedBox(height: 24),

          // Atalho para consumo de água
          FilledButton.tonalIcon(
            icon: const Icon(Icons.water_drop_rounded),
            label: const Text('Ver Consumo de Água'),
            onPressed: () => context.push('/water'),
          ),
        ],
      ),
    );
  }
}
