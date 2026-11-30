import 'package:flutter/material.dart';

import '../../domain/entities/workout_progress_template.dart';

/// Seletor horizontal com as fichas de treino que possuem sessões concluídas,
/// mais a opção especial "Todos".
class WorkoutSelectorBar extends StatelessWidget {
  const WorkoutSelectorBar({
    super.key,
    required this.templates,
    required this.selectedTemplateId,
    required this.onSelected,
  });

  final List<WorkoutProgressTemplate> templates;
  final String? selectedTemplateId;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // Fichas existentes com sessões concluídas
          for (final template in templates) ...[
            ChoiceChip(
              key: Key('workout_filter_chip_${template.id}'),
              label: Text(template.name),
              selected: selectedTemplateId == template.id,
              onSelected: (selected) {
                if (selected) {
                  onSelected(template.id);
                }
              },
              showCheckmark: false,
              avatar: Icon(
                Icons.fitness_center_rounded,
                size: 16,
                color: selectedTemplateId == template.id
                    ? theme.colorScheme.onSecondaryContainer
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 8),
          ],

          // Opção "Todos"
          ChoiceChip(
            key: const Key('workout_filter_chip_all'),
            label: const Text('Todos'),
            selected: selectedTemplateId == null,
            onSelected: (selected) {
              if (selected) {
                onSelected(null);
              }
            },
            showCheckmark: false,
            avatar: Icon(
              Icons.all_inclusive_rounded,
              size: 16,
              color: selectedTemplateId == null
                  ? theme.colorScheme.onSecondaryContainer
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
