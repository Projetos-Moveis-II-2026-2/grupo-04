import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:olimpus/core/constants/exercise_media.dart';
import 'package:olimpus/features/exercise/presentation/providers/substitution_provider.dart';
import 'package:olimpus/features/exercise/presentation/utils/exercise_labels.dart';

/// Abre o Bottom Sheet de substituição de exercício (#28).
///
/// Retorna o [SubstituteSuggestion] escolhido pelo usuário (ou null se cancelado).
Future<SubstituteSuggestion?> showExerciseSubstitutionSheet(
  BuildContext context,
  WidgetRef ref,
  String exerciseId, {
  Set<String> existingExerciseIds = const {},
}) {
  return showModalBottomSheet<SubstituteSuggestion>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (_, controller) => _SubstitutionSheetBody(
        exerciseId: exerciseId,
        existingExerciseIds: existingExerciseIds,
        controller: controller,
      ),
    ),
  );
}

/// Versão legada compatível que retorna diretamente o ID do exercício escolhido.
Future<String?> showSubstitutionSheet(
  BuildContext context,
  WidgetRef ref,
  String exerciseId, {
  Set<String> existingExerciseIds = const {},
}) async {
  final suggestion = await showExerciseSubstitutionSheet(
    context,
    ref,
    exerciseId,
    existingExerciseIds: existingExerciseIds,
  );
  return suggestion?.id;
}

class _SubstitutionSheetBody extends ConsumerWidget {
  const _SubstitutionSheetBody({
    required this.exerciseId,
    required this.existingExerciseIds,
    required this.controller,
  });

  final String exerciseId;
  final Set<String> existingExerciseIds;
  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalogAsync = ref.watch(substitutesProvider(exerciseId));
    final aiState = ref.watch(substituteAiProvider(exerciseId));
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Substituir exercício',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Fechar',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: catalogAsync.when(
            loading: () => Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    'Buscando substituições...',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            error: (err, _) {
              if (aiState is SubstituteAiData &&
                  aiState.suggestions.isNotEmpty) {
                // Se a IA tem resultados mas o catálogo falhou, mostra os resultados da IA
                return _buildList(
                  context,
                  ref,
                  catalogItems: const [],
                  aiItems: aiState.suggestions,
                  aiState: aiState,
                  theme: theme,
                  colorScheme: colorScheme,
                );
              }
              final message = _mapErrorMessage(err);
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.cloud_off, size: 48, color: colorScheme.error),
                      const SizedBox(height: 12),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.tonal(
                        onPressed: () {
                          ref.invalidate(substitutesProvider(exerciseId));
                        },
                        child: const Text('Tentar de novo'),
                      ),
                    ],
                  ),
                ),
              );
            },
            data: (catalogItems) {
              final aiItems = switch (aiState) {
                SubstituteAiData(:final suggestions) => suggestions,
                _ => const <SubstituteSuggestion>[],
              };

              final isCompletelyEmpty =
                  catalogItems.isEmpty &&
                  aiItems.isEmpty &&
                  aiState is! SubstituteAiLoading &&
                  aiState is! SubstituteAiError;

              if (isCompletelyEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.search_off,
                          size: 48,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Nenhuma substituição encontrada para este exercício.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          icon: const Icon(Icons.auto_awesome),
                          label: const Text('Pedir sugestões à IA'),
                          onPressed: () => ref
                              .read(substituteAiProvider(exerciseId).notifier)
                              .request(),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return _buildList(
                context,
                ref,
                catalogItems: catalogItems,
                aiItems: aiItems,
                aiState: aiState,
                theme: theme,
                colorScheme: colorScheme,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildList(
    BuildContext context,
    WidgetRef ref, {
    required List<SubstituteSuggestion> catalogItems,
    required List<SubstituteSuggestion> aiItems,
    required SubstituteAiState aiState,
    required ThemeData theme,
    required ColorScheme colorScheme,
  }) {
    return ListView(
      controller: controller,
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        // Seção do Botão ou Status da IA
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: _buildAiSectionHeader(
            context,
            ref,
            aiState,
            theme,
            colorScheme,
          ),
        ),

        // Lista de Sugestões da IA (se houver)
        if (aiItems.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                Icon(Icons.auto_awesome, size: 18, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Sugestões da IA',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          for (final suggestion in aiItems)
            _SubstituteCard(
              suggestion: suggestion,
              isAlreadyInWorkout: _isAlreadyPresent(suggestion),
              onSelect: (selected) =>
                  _onSelectSuggestion(context, ref, selected),
            ),
          const SizedBox(height: 12),
        ],

        // Lista do Catálogo estruturado
        if (catalogItems.isNotEmpty) ...[
          if (aiItems.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                children: [
                  Icon(
                    Icons.fitness_center,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Substituições do catálogo',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          for (final suggestion in catalogItems)
            _SubstituteCard(
              suggestion: suggestion,
              isAlreadyInWorkout: _isAlreadyPresent(suggestion),
              onSelect: (selected) =>
                  _onSelectSuggestion(context, ref, selected),
            ),
        ],

        if (catalogItems.isEmpty && aiItems.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Center(
              child: Text(
                'Nenhuma substituição disponível no momento.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    );
  }

  bool _isAlreadyPresent(SubstituteSuggestion suggestion) {
    if (existingExerciseIds.isEmpty) return false;
    if (suggestion.id.isNotEmpty &&
        existingExerciseIds.contains(suggestion.id)) {
      return true;
    }
    if (suggestion.externalId != null &&
        existingExerciseIds.contains(suggestion.externalId!)) {
      return true;
    }
    return false;
  }

  void _onSelectSuggestion(
    BuildContext context,
    WidgetRef ref,
    SubstituteSuggestion selected,
  ) async {
    if (!selected.isSelectable) return;

    if (_isAlreadyPresent(selected)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Este exercício já faz parte da lista.')),
      );
      return;
    }

    // Mapeia para o catálogo local via repositório garantindo ID no formato padrão, nome pt-BR e imagem
    final repo = ref.read(substituteRepositoryProvider);
    final mapped = await repo.resolveCatalogExercise(
      selected.id,
      fallbackName: selected.name,
      fallbackImageUrl: selected.imageUrl,
      fallbackEquipment: selected.equipment,
    );

    if (context.mounted) {
      Navigator.of(context).pop(mapped ?? selected);
    }
  }

  Widget _buildAiSectionHeader(
    BuildContext context,
    WidgetRef ref,
    SubstituteAiState aiState,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return switch (aiState) {
      SubstituteAiIdle() => SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: const Icon(Icons.auto_awesome),
          label: const Text('Pedir sugestões à IA'),
          onPressed: () =>
              ref.read(substituteAiProvider(exerciseId).notifier).request(),
        ),
      ),
      SubstituteAiLoading() => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colorScheme.primaryContainer.withAlpha(50),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colorScheme.primary.withAlpha(80)),
        ),
        child: Row(
          children: [
            const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Consultando sugestões da IA...',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
      SubstituteAiError(:final message) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colorScheme.errorContainer.withAlpha(60),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colorScheme.error.withAlpha(80)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline, size: 20, color: colorScheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onErrorContainer,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => ref
                    .read(substituteAiProvider(exerciseId).notifier)
                    .request(),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Tentar novamente'),
              ),
            ),
          ],
        ),
      ),
      SubstituteAiData() => const SizedBox.shrink(),
    };
  }

  String _mapErrorMessage(Object error) {
    if (error is SubstituteException) return error.userMessage;
    return 'Não foi possível buscar substituições do catálogo.';
  }
}

class _SubstituteCard extends StatelessWidget {
  const _SubstituteCard({
    required this.suggestion,
    required this.isAlreadyInWorkout,
    required this.onSelect,
  });

  final SubstituteSuggestion suggestion;
  final bool isAlreadyInWorkout;
  final ValueChanged<SubstituteSuggestion> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isSelectable = suggestion.isSelectable && !isAlreadyInWorkout;

    return ListTile(
      onTap: isSelectable ? () => onSelect(suggestion) : null,
      enabled: isSelectable,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: suggestion.imageUrl != null && suggestion.imageUrl!.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: ExerciseMedia.normalize(suggestion.imageUrl!),
                width: 56,
                height: 56,
                fit: BoxFit.cover,
                placeholder: (_, _) => const SizedBox(
                  width: 56,
                  height: 56,
                  child: Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
                errorWidget: (_, _, _) => Container(
                  width: 56,
                  height: 56,
                  color: colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.fitness_center),
                ),
              )
            : Container(
                width: 56,
                height: 56,
                color: colorScheme.surfaceContainerHighest,
                child: const Icon(Icons.fitness_center),
              ),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              suggestion.name,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: isSelectable
                    ? colorScheme.onSurface
                    : colorScheme.onSurface.withAlpha(120),
              ),
            ),
          ),
          if (suggestion.isAi)
            Container(
              margin: const EdgeInsets.only(left: 6),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'IA',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                ),
              ),
            ),
          if (isAlreadyInWorkout)
            Container(
              margin: const EdgeInsets.only(left: 6),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Já adicionado',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSecondaryContainer,
                  fontWeight: FontWeight.bold,
                  fontSize: 10,
                ),
              ),
            ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (suggestion.equipment != null &&
              suggestion.equipment!.trim().isNotEmpty)
            Text(
              equipmentLabel(suggestion.equipment),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          if (suggestion.reason != null && suggestion.reason!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                suggestion.reason!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.primary,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
        ],
      ),
      isThreeLine:
          suggestion.reason != null && suggestion.reason!.trim().isNotEmpty,
      trailing: isSelectable ? const Icon(Icons.chevron_right, size: 20) : null,
    );
  }
}
