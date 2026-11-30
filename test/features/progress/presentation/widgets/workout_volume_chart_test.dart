import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/features/progress/domain/entities/workout_volume_point.dart';
import 'package:olimpus/features/progress/presentation/widgets/workout_volume_chart.dart';

void main() {
  group('WorkoutVolumeChart Widget Tests', () {
    testWidgets('exibe gráfico de volume com métricas quando há 2+ pontos', (
      tester,
    ) async {
      final points = [
        WorkoutVolumePoint(
          sessionId: 's-1',
          date: DateTime(2026, 10, 1, 10, 0),
          volumeKg: 1000.0,
        ),
        WorkoutVolumePoint(
          sessionId: 's-2',
          date: DateTime(2026, 10, 5, 10, 0),
          volumeKg: 1200.0,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkoutVolumeChart(templateName: 'Treino A', points: points),
          ),
        ),
      );

      expect(find.text('Volume por sessão'), findsOneWidget);
      expect(find.text('Treino A'), findsOneWidget);
      expect(find.text('Máx: 1.200 kg'), findsOneWidget);
      expect(find.text('Última'), findsOneWidget);
      expect(find.text('1.200 kg'), findsOneWidget);
      expect(find.text('Sessões'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Variação'), findsOneWidget);
      expect(find.text('+200 kg'), findsOneWidget);
    });

    testWidgets('exibe mensagem orientativa quando há apenas 1 ponto', (
      tester,
    ) async {
      final points = [
        WorkoutVolumePoint(
          sessionId: 's-1',
          date: DateTime(2026, 10, 1, 10, 0),
          volumeKg: 1000.0,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkoutVolumeChart(templateName: 'Treino A', points: points),
          ),
        ),
      );

      expect(
        find.textContaining(
          '1 sessão registrada. A curva de volume será traçada',
        ),
        findsOneWidget,
      );
    });

    testWidgets('não renderiza nada se lista for vazia', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: WorkoutVolumeChart(templateName: 'Treino A', points: []),
          ),
        ),
      );

      expect(find.text('Volume por sessão'), findsNothing);
    });
  });
}
