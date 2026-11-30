import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:olimpus/core/widgets/app_error_widget.dart';
import 'package:olimpus/features/auth/domain/entities/app_user.dart';
import 'package:olimpus/features/auth/presentation/providers/auth_providers.dart';
import 'package:olimpus/features/progress/domain/entities/exercise_load_point.dart';
import 'package:olimpus/features/progress/presentation/pages/exercise_progress_detail_page.dart';
import 'package:olimpus/features/progress/presentation/providers/progress_providers.dart';
import 'package:olimpus/features/progress/presentation/widgets/exercise_load_chart.dart';
import 'package:olimpus/features/progress/presentation/widgets/progress_skeletons.dart';
import 'package:olimpus/features/progress/presentation/widgets/session_history_list.dart';

void main() {
  const testUser = AppUser(
    id: 'user-test-123',
    email: 'atleta@olimpus.app',
    emailConfirmedAt: null,
  );

  const exerciseId = 'ex-bench';
  const exerciseName = 'Supino Reto com Barra';

  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
  });

  group('ExerciseProgressDetailPage Widget Tests', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      binding.platformDispatcher.views.first.physicalSize = const Size(
        800,
        1600,
      );
      binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
    });

    tearDown(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      binding.platformDispatcher.views.first.resetPhysicalSize();
      binding.platformDispatcher.views.first.resetDevicePixelRatio();
    });

    testWidgets('exibe skeleton durante o carregamento', (tester) async {
      final progressionCtrl = StreamController<List<ExerciseLoadPoint>>();
      addTearDown(progressionCtrl.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(testUser),
            exerciseNameProvider(exerciseId)
                .overrideWith((ref) => Future.value(exerciseName)),
            exerciseDetailProgressionProvider(exerciseId)
                .overrideWith((ref) => progressionCtrl.stream),
          ],
          child: const MaterialApp(
            home: ExerciseProgressDetailPage(
              exerciseId: exerciseId,
              initialExerciseName: exerciseName,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(ExerciseDetailSkeleton), findsOneWidget);
      expect(find.text(exerciseName), findsOneWidget);
    });

    testWidgets('exibe AppErrorWidget em caso de falha', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(testUser),
            exerciseNameProvider(exerciseId)
                .overrideWith((ref) => Future.value(exerciseName)),
            exerciseDetailProgressionProvider(exerciseId).overrideWith(
              (ref) =>
                  Stream.error(Exception('Erro ao buscar dados do exercício')),
            ),
          ],
          child: const MaterialApp(
            home: ExerciseProgressDetailPage(
              exerciseId: exerciseId,
              initialExerciseName: exerciseName,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AppErrorWidget), findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);
    });

    testWidgets('exibe estado vazio quando não há pontos de carga', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(testUser),
            exerciseNameProvider(exerciseId)
                .overrideWith((ref) => Future.value(exerciseName)),
            exerciseDetailProgressionProvider(exerciseId)
                .overrideWith((ref) => Stream.value(const [])),
          ],
          child: const MaterialApp(
            home: ExerciseProgressDetailPage(
              exerciseId: exerciseId,
              initialExerciseName: exerciseName,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nenhum dado de carga registrado'), findsOneWidget);
      expect(
        find.textContaining('Complete séries com carga neste exercício'),
        findsOneWidget,
      );
    });

    testWidgets(
      'exibe gráfico de evolução de carga e histórico de sessões com dados',
      (tester) async {
        final points = [
          ExerciseLoadPoint(
            sessionId: 's-1',
            date: DateTime(2026, 9, 1, 10, 0),
            maxWeightKg: 60.0,
          ),
          ExerciseLoadPoint(
            sessionId: 's-2',
            date: DateTime(2026, 9, 5, 10, 0),
            maxWeightKg: 65.0,
          ),
          ExerciseLoadPoint(
            sessionId: 's-3',
            date: DateTime(2026, 9, 10, 10, 0),
            maxWeightKg: 70.0,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(testUser),
              exerciseNameProvider(exerciseId)
                  .overrideWith((ref) => Future.value(exerciseName)),
              exerciseDetailProgressionProvider(exerciseId)
                  .overrideWith((ref) => Stream.value(points)),
            ],
            child: const MaterialApp(
              home: ExerciseProgressDetailPage(
                exerciseId: exerciseId,
                initialExerciseName: exerciseName,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(exerciseName), findsWidgets);
        expect(find.byType(ExerciseLoadChart), findsOneWidget);
        expect(find.byType(SessionHistoryList), findsOneWidget);

        expect(find.text('PR: 70 kg'), findsOneWidget);
        expect(find.text('70 kg'), findsWidgets); // Atual e na lista
        expect(find.text('+10 kg'), findsOneWidget); // 70 - 60 = +10
        expect(find.text('3 treinos'), findsOneWidget);
      },
    );

    testWidgets('renderiza sem erro em tema escuro', (tester) async {
      final points = [
        ExerciseLoadPoint(
          sessionId: 's-1',
          date: DateTime(2026, 9, 1, 10, 0),
          maxWeightKg: 60.0,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(testUser),
            exerciseNameProvider(exerciseId)
                .overrideWith((ref) => Future.value(exerciseName)),
            exerciseDetailProgressionProvider(exerciseId)
                .overrideWith((ref) => Stream.value(points)),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: const ExerciseProgressDetailPage(
              exerciseId: exerciseId,
              initialExerciseName: exerciseName,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ExerciseProgressDetailPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
