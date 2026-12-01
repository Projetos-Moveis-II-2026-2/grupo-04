import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:olimpus/core/utils/ui_feedback_extension.dart';
import 'package:olimpus/features/exercise/presentation/widgets/substitution_sheet.dart';
import 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart';
import 'package:olimpus/features/workout/domain/entities/workout_session_entity.dart';
import 'package:olimpus/features/workout/domain/usecases/compute_volume.dart';
import 'package:olimpus/features/workout/presentation/providers/rest_timer_providers.dart';
import 'package:olimpus/features/workout/presentation/providers/workout_session_providers.dart';
import 'package:olimpus/features/workout/presentation/widgets/load_suggestion_sheet.dart';
import 'package:olimpus/features/workout/presentation/widgets/rest_timer_bar.dart';
import 'package:olimpus/features/workout/presentation/widgets/session_set_row.dart';

/// Tela de execução do treino: registra séries (peso/reps/concluída) com a
/// carga da última sessão do mesmo exercício lado a lado.
class WorkoutSessionPage extends ConsumerStatefulWidget {
  const WorkoutSessionPage({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<WorkoutSessionPage> createState() => _WorkoutSessionPageState();
}

class _WorkoutSessionPageState extends ConsumerState<WorkoutSessionPage> {
  /// Valores otimistas por série, para que toques rápidos em +/- não usem um
  /// estado defasado enquanto o Drift ainda não emitiu a atualização.
  final Map<String, SessionSet> _pending = {};
  bool _finishing = false;

  SessionSet _current(SessionSet fromDb) => _pending[fromDb.id] ?? fromDb;

  /// Estado atual (otimista ou do banco) de uma série pelo ID.
  SessionSet? _lookup(String id) {
    if (_pending[id] case final s?) return s;
    final session = ref
        .read(workoutSessionStreamProvider(widget.sessionId))
        .value;
    for (final e in session?.exercises ?? const <SessionExercise>[]) {
      for (final s in e.sets) {
        if (s.id == id) return s;
      }
    }
    return null;
  }

  /// Atualiza a série na tela e persiste; `false` se a gravação falhar.
  Future<bool> _updateSet(SessionSet set) async {
    final justCompleted =
        set.completed && !(_lookup(set.id)?.completed ?? false);
    if (justCompleted && ref.read(restTimerSettingsProvider).autoStart) {
      ref.read(restTimerProvider.notifier).start();
    }
    setState(() => _pending[set.id] = set);
    try {
      await ref.read(updateSessionSetUseCaseProvider)(set);
      return true;
    } on Object catch (e) {
      if (!mounted) return false;
      setState(() => _pending.remove(set.id));
      context.showErrorSnackBar(e);
      return false;
    }
  }

  Future<void> _openSuggestion(
    SessionExercise exercise,
    WorkoutSessionEntity session,
  ) async {
    final suggestion = await showLoadSuggestionSheet(
      context,
      ref,
      suggestionKey: (userId: session.userId, exerciseId: exercise.exerciseId),
      exerciseName: exercise.exerciseName,
      canApply:
          !session.isCompleted &&
          exercise.sets.any((s) => !_current(s).completed),
    );
    if (suggestion == null || !mounted) return;
    await _applySuggestion(exercise.exerciseId, suggestion);
  }

  /// Preenche peso e reps sugeridos nas séries não concluídas do exercício.
  /// Um valor nulo mantém o que a série já tem.
  Future<void> _applySuggestion(
    String exerciseId,
    LoadSuggestion suggestion,
  ) async {
    final session = ref
        .read(workoutSessionStreamProvider(widget.sessionId))
        .value;
    if (session == null || session.isCompleted) return;
    final targets = [
      for (final e in session.exercises)
        if (e.exerciseId == exerciseId)
          for (final s in e.sets)
            if (!_current(s).completed) _current(s),
    ];
    if (targets.isEmpty) return;

    final saved = await Future.wait([
      for (final s in targets)
        _updateSet(
          s.copyWith(
            weightKg: suggestion.nextWeightKg,
            reps: suggestion.nextReps,
          ),
        ),
    ]);
    // Em caso de falha, o snackbar de erro de _updateSet prevalece.
    if (!mounted || saved.contains(false)) return;
    context.showSuccessSnackBar('Sugestão aplicada nas séries pendentes.');
  }

  Future<void> _addSet(String exerciseId) async {
    try {
      await ref.read(addSessionSetUseCaseProvider)(
        sessionId: widget.sessionId,
        exerciseId: exerciseId,
      );
    } on Object catch (e) {
      if (mounted) context.showErrorSnackBar(e);
    }
  }

  Future<void> _substituteExercise(
    SessionExercise exercise,
    WorkoutSessionEntity session,
  ) async {
    final pendingSets = exercise.sets.where((s) => !s.completed).toList();
    if (pendingSets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não há séries pendentes para substituir neste exercício.',
          ),
        ),
      );
      return;
    }

    final existingIds = session.exercises.map((e) => e.exerciseId).toSet();

    final selected = await showExerciseSubstitutionSheet(
      context,
      ref,
      exercise.exerciseId,
      existingExerciseIds: existingIds,
    );

    if (selected == null || !mounted) return;

    if (existingIds.contains(selected.id) ||
        (selected.externalId != null &&
            existingIds.contains(selected.externalId!))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Este exercício já está no treino.')),
      );
      return;
    }

    // Limpa o estado otimista _pending das séries movidas
    setState(() {
      for (final s in pendingSets) {
        _pending.remove(s.id);
      }
    });

    try {
      await ref.read(substituteWorkoutSessionExerciseUseCaseProvider)(
        sessionId: widget.sessionId,
        oldExerciseId: exercise.exerciseId,
        newExerciseId: selected.id,
      );
      if (mounted) {
        context.showSuccessSnackBar(
          'Exercício substituído por "${selected.name}".',
        );
      }
    } on Object catch (e) {
      if (mounted) {
        context.showErrorSnackBar(e);
      }
    }
  }

  Future<void> _finish(WorkoutSessionEntity session) async {
    final completed = session.exercises.fold<int>(
      0,
      (sum, e) => sum + e.sets.where((s) => _current(s).completed).length,
    );

    if (completed == 0) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Treino sem séries'),
          content: const Text(
            'É necessário concluir ao menos uma série para salvar o treino.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Continuar treino'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Descartar treino'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;

      setState(() => _finishing = true);
      try {
        await ref.read(discardWorkoutSessionUseCaseProvider)(widget.sessionId);
        if (!mounted) return;
        ref.read(restTimerProvider.notifier).stop();
        context.showSuccessSnackBar('Treino descartado');
        final popped = await Navigator.of(context).maybePop();
        if (popped || !mounted) return;
        final router = GoRouter.maybeOf(context);
        if (router != null) {
          router.go('/workout');
        } else {
          setState(() => _finishing = false);
        }
      } on Object catch (e) {
        if (!mounted) return;
        setState(() => _finishing = false);
        context.showErrorSnackBar(e);
      }
      return;
    }

    final pendingSets = session.totalSets - completed;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Concluir treino'),
        content: Text(
          pendingSets > 0
              ? '$pendingSets série(s) não concluída(s) serão descartadas. '
                    'Deseja concluir o treino?'
              : 'Deseja concluir o treino?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Continuar treinando'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Concluir'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _finishing = true);
    try {
      await ref.read(completeWorkoutSessionUseCaseProvider)(widget.sessionId);
      if (!mounted) return;
      ref.read(restTimerProvider.notifier).stop();
      context.showSuccessSnackBar('Treino concluído! Bom trabalho 💪');
      final popped = await Navigator.of(context).maybePop();
      if (popped || !mounted) return;
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        router.go('/workout');
      } else {
        setState(() => _finishing = false);
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _finishing = false);
      context.showErrorSnackBar(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessionAsync = ref.watch(
      workoutSessionStreamProvider(widget.sessionId),
    );

    ref.listen(workoutSessionStreamProvider(widget.sessionId), (_, next) {
      final session = next.value;
      if (session == null || _pending.isEmpty) return;
      for (final ex in session.exercises) {
        for (final s in ex.sets) {
          if (_pending[s.id] == s) _pending.remove(s.id);
        }
      }
    });

    return sessionAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('Erro ao carregar o treino: $e')),
      ),
      data: (session) {
        if (session == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Sessão de treino não encontrada.')),
          );
        }
        return _buildSession(context, session);
      },
    );
  }

  Widget _buildSession(BuildContext context, WorkoutSessionEntity session) {
    final theme = Theme.of(context);
    final completed = session.exercises.fold<int>(
      0,
      (sum, e) => sum + e.sets.where((s) => _current(s).completed).length,
    );
    final total = session.totalSets;
    // Volume ao vivo a partir dos valores otimistas (reflete cada toque).
    const computeVolume = ComputeVolume();
    final volume = computeVolume([
      for (final e in session.exercises)
        SessionExercise(
          exerciseId: e.exerciseId,
          exerciseName: e.exerciseName,
          sets: [for (final s in e.sets) _current(s)],
        ),
    ]);

    return Scaffold(
      appBar: AppBar(
        title: Text(session.templateName ?? 'Treino'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: LinearProgressIndicator(
                        value: total == 0 ? 0 : completed / total,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '$completed/$total séries',
                      style: theme.textTheme.labelMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.fitness_center,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Volume total: ${formatVolume(volume.total)} kg',
                        key: const ValueKey('session-volume'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        itemCount: session.exercises.length,
        itemBuilder: (context, index) {
          final exercise = session.exercises[index];
          return _ExerciseCard(
            exercise: exercise,
            volumeKg: volume.of(exercise.exerciseId),
            previousVolumeKg: computeVolume.ofSets(exercise.previousSets),
            readOnly: session.isCompleted,
            current: _current,
            onSetChanged: _updateSet,
            onAddSet: () => _addSet(exercise.exerciseId),
            onSubstitute: () => _substituteExercise(exercise, session),
            onSuggestion: () => _openSuggestion(exercise, session),
          );
        },
      ),
      bottomNavigationBar: session.isCompleted
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const RestTimerBar(),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      key: const ValueKey('finish-session'),
                      onPressed: _finishing ? null : () => _finish(session),
                      icon: _finishing
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.flag_outlined),
                      label: const Text('Concluir treino'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _ExerciseCard extends StatelessWidget {
  const _ExerciseCard({
    required this.exercise,
    required this.volumeKg,
    required this.previousVolumeKg,
    required this.readOnly,
    required this.current,
    required this.onSetChanged,
    required this.onAddSet,
    required this.onSuggestion,
    this.onSubstitute,
  });

  final SessionExercise exercise;
  final double volumeKg;
  final double previousVolumeKg;
  final bool readOnly;
  final SessionSet Function(SessionSet) current;
  final ValueChanged<SessionSet> onSetChanged;
  final VoidCallback onAddSet;
  final VoidCallback onSuggestion;
  final VoidCallback? onSubstitute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    exercise.exerciseName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  key: ValueKey('ai-suggestion-btn-${exercise.exerciseId}'),
                  icon: const Icon(Icons.auto_awesome),
                  color: theme.colorScheme.primary,
                  tooltip: 'Sugestão da IA',
                  visualDensity: VisualDensity.compact,
                  onPressed: onSuggestion,
                ),
                if (!readOnly && onSubstitute != null)
                  IconButton(
                    icon: const Icon(Icons.swap_horiz),
                    tooltip: 'Substituir exercício',
                    visualDensity: VisualDensity.compact,
                    onPressed: onSubstitute,
                  ),
                // Largura limitada para o nome continuar legível em telas
                // estreitas, mesmo com volume alto ou fonte ampliada.
                Padding(
                  padding: const EdgeInsets.only(left: 4, right: 8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topRight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${formatVolume(volumeKg)} kg',
                            key: ValueKey('volume-${exercise.exerciseId}'),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          if (previousVolumeKg > 0)
                            Text(
                              'anterior: ${formatVolume(previousVolumeKg)} kg',
                              key: ValueKey(
                                'previous-volume-${exercise.exerciseId}',
                              ),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const SessionSetHeader(),
            for (final s in exercise.sets)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: IgnorePointer(
                  ignoring: readOnly,
                  child: SessionSetRow(
                    set: current(s),
                    previous: exercise.previousFor(s.setNumber),
                    onChanged: onSetChanged,
                  ),
                ),
              ),
            if (!readOnly)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: onAddSet,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Adicionar série'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
