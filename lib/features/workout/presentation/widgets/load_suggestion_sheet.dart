import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart';
import 'package:olimpus/features/workout/presentation/providers/suggestion_provider.dart';
import 'package:olimpus/features/workout/presentation/widgets/session_set_row.dart';

/// Abre o painel da sugestão de carga por IA de um exercício.
///
/// Deve ser chamado apenas em resposta a um toque do usuário: se a sugestão
/// ainda não foi pedida (estado idle), a chamada à IA é feita aqui. Reabrir com
/// um resultado já carregado não chama de novo.
///
/// Retorna a sugestão quando o usuário toca em "Aplicar nas séries" (botão
/// exibido somente com [canApply] e ao menos um valor sugerido); `null` quando
/// o painel é apenas fechado.
Future<LoadSuggestion?> showLoadSuggestionSheet(
  BuildContext context,
  WidgetRef ref, {
  required LoadSuggestionKey suggestionKey,
  required String exerciseName,
  required bool canApply,
}) {
  final provider = suggestionProvider(suggestionKey);
  if (ref.read(provider) is LoadSuggestionIdle) {
    unawaited(ref.read(provider.notifier).request());
  }
  return showModalBottomSheet<LoadSuggestion>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _LoadSuggestionSheet(
      suggestionKey: suggestionKey,
      exerciseName: exerciseName,
      canApply: canApply,
    ),
  );
}

class _LoadSuggestionSheet extends ConsumerWidget {
  const _LoadSuggestionSheet({
    required this.suggestionKey,
    required this.exerciseName,
    required this.canApply,
  });

  final LoadSuggestionKey suggestionKey;
  final String exerciseName;
  final bool canApply;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(suggestionProvider(suggestionKey));
    final theme = Theme.of(context);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.auto_awesome,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    exerciseName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ...switch (state) {
              // Idle só aparece se o estado for descartado com o painel aberto.
              LoadSuggestionIdle() ||
              LoadSuggestionLoading() => _buildLoading(context),
              LoadSuggestionData(:final result) => _buildData(context, result),
              LoadSuggestionError(:final kind, :final nextAvailableAt) =>
                _buildError(
                  context,
                  ref,
                  kind: kind,
                  nextAvailableAt: nextAvailableAt,
                ),
            },
          ],
        ),
      ),
    );
  }

  List<Widget> _buildLoading(BuildContext context) {
    final theme = Theme.of(context);
    return [
      Row(
        children: [
          const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Calculando sugestão de carga…',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
    ];
  }

  List<Widget> _buildData(BuildContext context, LoadSuggestionResult result) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final suggestion = result.suggestion;
    final increase = suggestion.suggestIncrease;
    final hasValues =
        suggestion.nextWeightKg != null || suggestion.nextReps != null;

    return [
      Row(
        children: [
          Icon(
            increase ? Icons.trending_up : Icons.trending_flat,
            size: 20,
            color: colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              increase ? 'Pode aumentar a carga' : 'Mantenha a carga',
              style: theme.textTheme.titleSmall,
            ),
          ),
        ],
      ),
      if (hasValues) ...[
        const SizedBox(height: 8),
        Text(
          _nextValues(suggestion),
          key: const ValueKey('ai-suggestion-values'),
          style: theme.textTheme.headlineMedium?.copyWith(
            color: colorScheme.primary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
      if (suggestion.recommendation.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(suggestion.recommendation, style: theme.textTheme.bodyMedium),
      ],
      const SizedBox(height: 16),
      if (canApply && hasValues) ...[
        FilledButton.icon(
          key: const ValueKey('ai-suggestion-apply'),
          onPressed: () => Navigator.of(context).pop(suggestion),
          icon: const Icon(Icons.check, size: 18),
          label: const Text('Aplicar nas séries'),
        ),
        const SizedBox(height: 8),
      ],
      Text(
        'Nova sugestão em ${_fmtDayMonth(result.nextAvailableAt)}',
        textAlign: TextAlign.center,
        style: theme.textTheme.labelSmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    ];
  }

  List<Widget> _buildError(
    BuildContext context,
    WidgetRef ref, {
    required LoadSuggestionErrorKind kind,
    required DateTime? nextAvailableAt,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final ({IconData icon, Color iconColor, String message, bool canRetry})
    spec = switch (kind) {
      LoadSuggestionErrorKind.noHistory => (
        icon: Icons.history_toggle_off,
        iconColor: colorScheme.onSurfaceVariant,
        message:
            'Sem histórico suficiente para este exercício. Conclua séries ou '
            'um treino com ele para liberar a sugestão.',
        canRetry: true,
      ),
      LoadSuggestionErrorKind.offline => (
        icon: Icons.wifi_off,
        iconColor: colorScheme.error,
        message:
            'Sem conexão com a internet. Conecte-se para pedir a sugestão '
            'da IA.',
        canRetry: true,
      ),
      LoadSuggestionErrorKind.rateLimited => (
        icon: Icons.schedule,
        iconColor: colorScheme.onSurfaceVariant,
        message: nextAvailableAt != null
            ? 'Limite semanal atingido para este exercício. '
                  'Nova sugestão disponível em ${_fmtDate(nextAvailableAt)}.'
            : 'Limite semanal atingido para este exercício. '
                  'Tente novamente em alguns dias.',
        canRetry: false,
      ),
      LoadSuggestionErrorKind.unavailable => (
        icon: Icons.cloud_off_outlined,
        iconColor: colorScheme.error,
        message:
            'Sugestão da IA indisponível no momento. Tente novamente mais '
            'tarde.',
        canRetry: true,
      ),
    };

    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(spec.icon, size: 20, color: spec.iconColor),
          const SizedBox(width: 12),
          Expanded(
            child: Text(spec.message, style: theme.textTheme.bodyMedium),
          ),
        ],
      ),
      const SizedBox(height: 8),
      if (spec.canRetry)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: ValueKey('ai-suggestion-retry-${suggestionKey.exerciseId}'),
            onPressed: () =>
                ref.read(suggestionProvider(suggestionKey).notifier).request(),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Tentar de novo'),
          ),
        ),
    ];
  }

  /// "62,5 kg × 10"; com um único valor, "62,5 kg" ou "10 reps".
  static String _nextValues(LoadSuggestion value) {
    // formatKg preserva o valor exato que será aplicado; só troca o separador.
    final weight = value.nextWeightKg == null
        ? null
        : '${formatKg(value.nextWeightKg).replaceAll('.', ',')} kg';
    final reps = value.nextReps;
    if (weight == null) return '$reps reps';
    return reps == null ? weight : '$weight × $reps';
  }

  static String _fmtDayMonth(DateTime date) {
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    return '$day/$month';
  }

  static String _fmtDate(DateTime date) =>
      '${_fmtDayMonth(date)}/${date.toLocal().year}';
}
