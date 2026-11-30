import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/features/progress/presentation/widgets/muscle_filter_chips.dart';

void main() {
  group('MuscleFilterChips Widget Tests', () {
    final groups = ['Peito', 'Tríceps', 'Ombros'];

    testWidgets('exibe Todos e os grupos musculares disponíveis', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MuscleFilterChips(
              availableGroups: groups,
              selectedGroup: null,
              onSelected: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Todos'), findsOneWidget);
      expect(find.text('Peito'), findsOneWidget);
      expect(find.text('Tríceps'), findsOneWidget);
      expect(find.text('Ombros'), findsOneWidget);
    });

    testWidgets('dispara callback ao selecionar grupo ou Todos', (
      tester,
    ) async {
      String? selected;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MuscleFilterChips(
              availableGroups: groups,
              selectedGroup: 'Peito',
              onSelected: (val) => selected = val,
            ),
          ),
        ),
      );

      // Clica em Tríceps
      await tester.tap(find.byKey(const Key('muscle_chip_Tríceps')));
      expect(selected, 'Tríceps');

      // Clica em Todos
      await tester.tap(find.byKey(const Key('muscle_chip_all')));
      expect(selected, isNull);
    });

    testWidgets('não renderiza nada se lista de grupos for vazia', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MuscleFilterChips(
              availableGroups: const [],
              selectedGroup: null,
              onSelected: (_) {},
            ),
          ),
        ),
      );

      expect(find.byType(FilterChip), findsNothing);
    });
  });
}
