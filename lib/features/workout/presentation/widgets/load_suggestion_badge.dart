import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart';
import 'package:olimpus/features/workout/presentation/providers/suggestion_provider.dart';
import 'package:olimpus/features/workout/presentation/widgets/session_set_row.dart';

/// Botão e painel sob demanda da sugestão de carga por IA no cartão de exercício.
///
/// Nunca chama a IA automaticamente: exibe o botão "Sugestão da IA" até que o
/// usuário toque nele.
class LoadSuggestionBadge extends ConsumerWidget {
  const LoadSuggestionBadge({
    super.key,
    required this.userId,
    required this.exerciseId,
  });

  final String userId;
  final String exerciseId;

  LoadSuggestionKey get _key => (userId: userId, exerciseId: exerciseId);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(suggestionProvider(_key));
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return switch (state) {
      LoadSuggestionIdle() => Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: ValueKey('ai-suggestion-btn-$exerciseId'),
          onPressed: () =>
              ref.read(suggestionProvider(_key).notifier).request(),
          icon: const Icon(Icons.auto_awesome, size: 18),
          label: const Text('Sugestão da IA'),
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ),
      LoadSuggestionLoading() => _BadgeContainer(
        background: colorScheme.surfaceContainerLow,
        borderColor: colorScheme.outlineVariant,
        child: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Calculando sugestão de carga…',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
      LoadSuggestionData(:final result) => _buildData(context, result),
      LoadSuggestionError(:final kind, :final nextAvailableAt) => _buildError(
        context,
        ref,
        kind: kind,
        nextAvailableAt: nextAvailableAt,
      ),
    };
  }

  Widget _buildData(BuildContext context, LoadSuggestionResult result) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final suggestion = result.suggestion;
    final increase = suggestion.suggestIncrease;

    final accentColor = increase ? colorScheme.primary : colorScheme.tertiary;
    final containerColor = increase
        ? colorScheme.primaryContainer.withValues(alpha: 0.45)
        : colorScheme.tertiaryContainer.withValues(alpha: 0.45);
    final titleColor = increase
        ? colorScheme.onPrimaryContainer
        : colorScheme.onTertiaryContainer;
    final borderColor = accentColor.withValues(alpha: 0.3);

    return _BadgeContainer(
      background: containerColor,
      borderColor: borderColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                increase ? Icons.trending_up : Icons.fitness_center,
                size: 18,
                color: accentColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  increase ? 'Pode aumentar a carga!' : 'Mantenha a carga',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: titleColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (suggestion.recommendation.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              suggestion.recommendation,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurface,
              ),
            ),
          ],
          if (suggestion.nextWeightKg != null ||
              suggestion.nextReps != null) ...[
            const SizedBox(height: 6),
            Text(
              _nextLine(suggestion),
              style: theme.textTheme.labelMedium?.copyWith(
                color: accentColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            _dateFooter(result),
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(
    BuildContext context,
    WidgetRef ref, {
    required LoadSuggestionErrorKind kind,
    required DateTime? nextAvailableAt,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final ({
      IconData icon,
      Color background,
      Color border,
      Color iconColor,
      Color textColor,
      String message,
      bool canRetry,
    })
    spec = switch (kind) {
      LoadSuggestionErrorKind.noHistory => (
        icon: Icons.history_toggle_off,
        background: colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
        border: colorScheme.outlineVariant,
        iconColor: colorScheme.onSurfaceVariant,
        textColor: colorScheme.onSurface,
        message:
            'Sem histórico suficiente para este exercício. Conclua séries ou '
            'um treino com ele para liberar a sugestão.',
        canRetry: true,
      ),
      LoadSuggestionErrorKind.offline => (
        icon: Icons.wifi_off,
        background: colorScheme.errorContainer.withValues(alpha: 0.45),
        border: colorScheme.error.withValues(alpha: 0.3),
        iconColor: colorScheme.error,
        textColor: colorScheme.onErrorContainer,
        message: 'Sem conexão com a internet. Conecte-se para pedir a sugestão da IA.',
        canRetry: true,
      ),
      LoadSuggestionErrorKind.rateLimited => (
        icon: Icons.schedule,
        background: colorScheme.secondaryContainer.withValues(alpha: 0.45),
        border: colorScheme.secondary.withValues(alpha: 0.3),
        iconColor: colorScheme.onSecondaryContainer,
        textColor: colorScheme.onSecondaryContainer,
        message: nextAvailableAt != null
            ? 'Limite semanal atingido para este exercício. '
                  'Nova sugestão disponível em ${_fmtDate(nextAvailableAt)}.'
            : 'Limite semanal atingido para este exercício. '
                  'Tente novamente em alguns dias.',
        canRetry: false,
      ),
      LoadSuggestionErrorKind.unavailable => (
        icon: Icons.cloud_off_outlined,
        background: colorScheme.errorContainer.withValues(alpha: 0.45),
        border: colorScheme.error.withValues(alpha: 0.3),
        iconColor: colorScheme.error,
        textColor: colorScheme.onErrorContainer,
        message: 'Sugestão da IA indisponível no momento. Tente novamente mais tarde.',
        canRetry: true,
      ),
    };

    return _BadgeContainer(
      background: spec.background,
      borderColor: spec.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(spec.icon, size: 18, color: spec.iconColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  spec.message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: spec.textColor,
                  ),
                ),
              ),
            ],
          ),
          if (spec.canRetry) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: ValueKey('ai-suggestion-retry-$exerciseId'),
                onPressed: () =>
                    ref.read(suggestionProvider(_key).notifier).request(),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Tentar de novo'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _nextLine(LoadSuggestion value) {
    final parts = <String>[
      if (value.nextWeightKg != null)
        'Próxima carga: ${formatVolume(value.nextWeightKg!)} kg',
      if (value.nextReps != null) 'Reps: ${value.nextReps}',
    ];
    return parts.join(' · ');
  }

  static String _dateFooter(LoadSuggestionResult result) {
    final prefix = result.fromCache ? 'Salva em' : 'Gerada em';
    return '$prefix ${_fmtDate(result.fetchedAt)} · '
        'Nova disponível em ${_fmtDate(result.nextAvailableAt)}';
  }

  static String _fmtDate(DateTime date) {
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    return '$day/$month/${local.year}';
  }
}

class _BadgeContainer extends StatelessWidget {
  const _BadgeContainer({
    required this.background,
    required this.borderColor,
    required this.child,
  });

  final Color background;
  final Color borderColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: child,
    );
  }
}
