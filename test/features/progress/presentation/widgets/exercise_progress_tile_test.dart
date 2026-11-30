import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/features/progress/domain/entities/exercise_progress_item.dart';
import 'package:olimpus/features/progress/presentation/widgets/exercise_progress_tile.dart';

void main() {
  group('ExerciseProgressTile Widget Tests', () {
    testWidgets('exibe nome, carga e indicador de alta (+)', (tester) async {
      final item = ExerciseProgressItem(
        exerciseId: 'ex-1',
        name: 'Supino Reto',
        primaryMuscles: const ['chest'],
        lastWeightKg: 80.0,
        previousWeightKg: 75.0,
        variation: WeightVariationType.up,
        lastSessionDate: DateTime(2026, 10, 10),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExerciseProgressTile(item: item, onTap: () {}),
          ),
        ),
      );

      expect(find.text('Supino Reto'), findsOneWidget);
      expect(find.text('Última carga: 80 kg'), findsOneWidget);
      expect(find.text('+5 kg'), findsOneWidget);
      expect(find.byIcon(Icons.trending_up_rounded), findsOneWidget);
    });

    testWidgets('exibe indicador de queda (-)', (tester) async {
      final item = ExerciseProgressItem(
        exerciseId: 'ex-1',
        name: 'Supino Reto',
        primaryMuscles: const ['chest'],
        lastWeightKg: 70.0,
        previousWeightKg: 75.0,
        variation: WeightVariationType.down,
        lastSessionDate: DateTime(2026, 10, 10),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExerciseProgressTile(item: item, onTap: () {}),
          ),
        ),
      );

      expect(find.text('-5 kg'), findsOneWidget);
      expect(find.byIcon(Icons.trending_down_rounded), findsOneWidget);
    });

    testWidgets('exibe indicador de estabilidade', (tester) async {
      final item = ExerciseProgressItem(
        exerciseId: 'ex-1',
        name: 'Supino Reto',
        primaryMuscles: const ['chest'],
        lastWeightKg: 75.0,
        previousWeightKg: 75.0,
        variation: WeightVariationType.stable,
        lastSessionDate: DateTime(2026, 10, 10),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExerciseProgressTile(item: item, onTap: () {}),
          ),
        ),
      );

      expect(find.text('Estável'), findsOneWidget);
      expect(find.byIcon(Icons.trending_flat_rounded), findsOneWidget);
    });

    testWidgets('não exibe indicador de variação quando há apenas 1 sessão', (
      tester,
    ) async {
      final item = ExerciseProgressItem(
        exerciseId: 'ex-1',
        name: 'Supino Reto',
        primaryMuscles: const ['chest'],
        lastWeightKg: 75.0,
        previousWeightKg: null,
        variation: WeightVariationType.none,
        lastSessionDate: DateTime(2026, 10, 10),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExerciseProgressTile(item: item, onTap: () {}),
          ),
        ),
      );

      expect(find.text('Supino Reto'), findsOneWidget);
      expect(find.text('Última carga: 75 kg'), findsOneWidget);
      expect(find.text('Estável'), findsNothing);
      expect(find.byIcon(Icons.trending_up_rounded), findsNothing);
      expect(find.byIcon(Icons.trending_down_rounded), findsNothing);
      expect(find.byIcon(Icons.trending_flat_rounded), findsNothing);
    });
  });
}
