import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/features/progress/domain/entities/workout_progress_template.dart';
import 'package:olimpus/features/progress/presentation/widgets/workout_selector_bar.dart';

void main() {
  group('WorkoutSelectorBar Widget Tests', () {
    final templates = [
      WorkoutProgressTemplate(
        id: 't-1',
        name: 'Treino A',
        lastSessionDate: DateTime(2026, 10, 10),
      ),
      WorkoutProgressTemplate(
        id: 't-2',
        name: 'Treino B',
        lastSessionDate: DateTime(2026, 10, 5),
      ),
    ];

    testWidgets('exibe todas as fichas e a opção Todos', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkoutSelectorBar(
              templates: templates,
              selectedTemplateId: 't-1',
              onSelected: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Treino A'), findsOneWidget);
      expect(find.text('Treino B'), findsOneWidget);
      expect(find.text('Todos'), findsOneWidget);
    });

    testWidgets('dispara callback ao selecionar outra ficha ou Todos', (
      tester,
    ) async {
      String? selected;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkoutSelectorBar(
              templates: templates,
              selectedTemplateId: 't-1',
              onSelected: (val) => selected = val,
            ),
          ),
        ),
      );

      // Clica em Treino B
      await tester.tap(find.byKey(const Key('workout_filter_chip_t-2')));
      expect(selected, 't-2');

      // Clica em Todos
      await tester.tap(find.byKey(const Key('workout_filter_chip_all')));
      expect(selected, isNull);
    });
  });
}
