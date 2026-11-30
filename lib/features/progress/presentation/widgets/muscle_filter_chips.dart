import 'package:flutter/material.dart';

/// Chips de filtro por grupo muscular derivados de `muscleGroupTranslation`.
///
/// Exibe a opção "Todos" e apenas os grupos que possuem ao menos um exercício
/// na lista atual.
class MuscleFilterChips extends StatelessWidget {
  const MuscleFilterChips({
    super.key,
    required this.availableGroups,
    required this.selectedGroup,
    required this.onSelected,
  });

  final List<String> availableGroups;
  final String? selectedGroup;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    if (availableGroups.isEmpty) {
      return const SizedBox.shrink();
    }

    final isAllSelected = selectedGroup == null || selectedGroup == 'Todos';

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // Chip "Todos"
          FilterChip(
            key: const Key('muscle_chip_all'),
            label: const Text('Todos'),
            selected: isAllSelected,
            onSelected: (_) => onSelected(null),
            showCheckmark: false,
          ),
          const SizedBox(width: 8),

          // Chips dos grupos musculares presentes
          for (final group in availableGroups) ...[
            FilterChip(
              key: Key('muscle_chip_$group'),
              label: Text(group),
              selected: selectedGroup == group,
              onSelected: (selected) {
                onSelected(selected ? group : null);
              },
              showCheckmark: false,
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}
