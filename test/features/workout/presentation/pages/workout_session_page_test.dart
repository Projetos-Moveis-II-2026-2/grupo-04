import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart';
import 'package:olimpus/features/workout/domain/entities/workout_session_entity.dart';
import 'package:olimpus/features/workout/domain/entities/workout_template_entity.dart';
import 'package:olimpus/features/workout/domain/repositories/i_load_suggestion_repository.dart';
import 'package:olimpus/features/workout/domain/repositories/i_workout_session_repository.dart';
import 'package:olimpus/features/workout/presentation/pages/workout_session_page.dart';
import 'package:olimpus/features/workout/presentation/providers/suggestion_provider.dart';
import 'package:olimpus/features/workout/presentation/providers/workout_session_providers.dart';
import 'package:olimpus/core/notifications/local_notification_service.dart';
import 'package:olimpus/core/theme/app_theme.dart';
import 'package:olimpus/core/providers.dart';
import 'package:olimpus/features/workout/presentation/providers/rest_timer_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Repositório em memória que reemite a sessão a cada alteração.
class _FakeSessionRepository implements IWorkoutSessionRepository {
  _FakeSessionRepository(this.session);

  WorkoutSessionEntity session;
  final _controller = StreamController<WorkoutSessionEntity?>.broadcast();
  final updates = <SessionSet>[];
  var completed = false;
  var discarded = false;
  var failUpdates = false;

  void _emit() => _controller.add(session);

  @override
  Stream<WorkoutSessionEntity?> watchSession(String sessionId) async* {
    yield session;
    yield* _controller.stream;
  }

  @override
  Future<void> updateSet(SessionSet set) async {
    if (failUpdates) throw Exception('falha ao gravar');
    updates.add(set);
    session = WorkoutSessionEntity(
      id: session.id,
      userId: session.userId,
      templateName: session.templateName,
      startedAt: session.startedAt,
      completedAt: session.completedAt,
      exercises: [
        for (final e in session.exercises)
          SessionExercise(
            exerciseId: e.exerciseId,
            exerciseName: e.exerciseName,
            previousSets: e.previousSets,
            sets: [for (final s in e.sets) s.id == set.id ? set : s],
          ),
      ],
    );
    _emit();
  }

  @override
  Future<void> addSet({
    required String sessionId,
    required String exerciseId,
  }) async {}

  @override
  Future<void> completeSession(String sessionId) async => completed = true;

  @override
  Future<void> discardSession(String sessionId) async => discarded = true;

  @override
  Future<void> substituteExercise({
    required String sessionId,
    required String oldExerciseId,
    required String newExerciseId,
  }) async {}

  @override
  Future<String> startSession({
    required String userId,
    required WorkoutTemplateEntity template,
  }) async => session.id;
}

/// Registra as chamadas de notificação (som) sem tocar no plugin.
class _FakeNotifications implements LocalNotificationService {
  final calls = <String>[];

  @override
  Future<bool> requestPermission() async {
    calls.add('permission');
    return true;
  }

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required AlertChannel channel,
  }) async => calls.add('show:$title');

  @override
  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required AlertChannel channel,
  }) async => calls.add('schedule');

  @override
  Future<void> cancel(int id) async => calls.add('cancel');
}

/// Relógio controlado pelo teste (avança junto com `tester.pump`).
class _Clock {
  DateTime now = DateTime(2026, 11, 25, 10);
}

class _SpyLoadSuggestionRepository implements ILoadSuggestionRepository {
  _SpyLoadSuggestionRepository({this.nextWeightKg = 62.5, this.nextReps = 12});

  final double? nextWeightKg;
  final int? nextReps;
  final calls = <(String, String)>[];

  @override
  Future<LoadSuggestionResult> getSuggestion({
    required String userId,
    required String exerciseId,
  }) async {
    calls.add((userId, exerciseId));
    return LoadSuggestionResult(
      suggestion: LoadSuggestion(
        suggestIncrease: true,
        recommendation: 'Suba 2,5 kg na próxima série.',
        nextWeightKg: nextWeightKg,
        nextReps: nextReps,
      ),
      fetchedAt: DateTime(2026, 11, 25, 10),
      nextAvailableAt: DateTime(2026, 12, 2, 10),
    );
  }
}

void main() {
  late _FakeSessionRepository repo;
  late SharedPreferences prefs;
  late _FakeNotifications notifications;
  late _Clock clock;

  List<Override> overrides() => [
    workoutSessionRepositoryProvider.overrideWithValue(repo),
    sharedPreferencesProvider.overrideWithValue(prefs),
    localNotificationServiceProvider.overrideWithValue(notifications),
    restTimerClockProvider.overrideWithValue(() => clock.now),
  ];

  /// Avança relógio e timers juntos.
  Future<void> elapse(WidgetTester tester, Duration d) async {
    for (var i = 0; i < d.inSeconds; i++) {
      clock.now = clock.now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    notifications = _FakeNotifications();
    clock = _Clock();
    repo = _FakeSessionRepository(
      WorkoutSessionEntity(
        id: 's1',
        userId: 'u1',
        templateName: 'Treino A',
        startedAt: DateTime(2026, 11, 25),
        exercises: const [
          SessionExercise(
            exerciseId: 'bench',
            exerciseName: 'Supino reto',
            previousSets: [
              SessionSet(
                id: 'p1',
                sessionId: 's0',
                exerciseId: 'bench',
                setNumber: 1,
                weightKg: 60,
                reps: 10,
                completed: true,
              ),
            ],
            sets: [
              SessionSet(
                id: 'a',
                sessionId: 's1',
                exerciseId: 'bench',
                setNumber: 1,
                weightKg: 60,
                reps: 10,
              ),
              SessionSet(
                id: 'b',
                sessionId: 's1',
                exerciseId: 'bench',
                setNumber: 2,
                weightKg: 60,
                reps: 10,
              ),
            ],
          ),
        ],
      ),
    );
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides(),
        child: const MaterialApp(home: WorkoutSessionPage(sessionId: 's1')),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('mostra carga anterior lado a lado e progresso', (tester) async {
    await pump(tester);

    expect(find.text('Treino A'), findsOneWidget);
    expect(find.text('Supino reto'), findsOneWidget);
    expect(find.textContaining('Última sessão'), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('previous-a'))).data,
      '60×10',
    );
    // Série 2 não existia na última sessão.
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('previous-b'))).data,
      '—',
    );
    expect(find.text('0/2 séries'), findsOneWidget);
  });

  testWidgets('volume por exercício e total atualizam em tempo real (#40)', (
    tester,
  ) async {
    String text(String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key))).data!;

    await pump(tester);
    expect(text('volume-bench'), '0 kg');
    expect(text('previous-volume-bench'), 'anterior: 600 kg');
    expect(text('session-volume'), 'Volume total: 0 kg');

    // Concluir série 1 (60×10) → 600 kg.
    await tester.tap(find.byKey(const ValueKey('done-a')));
    await tester.pumpAndSettle();
    expect(text('volume-bench'), '600 kg');
    expect(text('session-volume'), 'Volume total: 600 kg');

    // +2,5 kg na série concluída → 62,5×10 = 625 kg.
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('weight-a')),
        matching: find.byIcon(Icons.add),
      ),
    );
    await tester.pumpAndSettle();
    expect(text('volume-bench'), '625 kg');

    // Concluir série 2 (60×10) → 1.225 kg (formato pt-BR).
    await tester.tap(find.byKey(const ValueKey('done-b')));
    await tester.pumpAndSettle();
    expect(text('session-volume'), 'Volume total: 1.225 kg');
  });

  testWidgets('ajuste rápido +/- de peso e reps e conclusão da série', (
    tester,
  ) async {
    await pump(tester);

    final weight = find.byKey(const ValueKey('weight-a'));
    await tester.tap(
      find.descendant(of: weight, matching: find.byIcon(Icons.add)),
    );
    await tester.pumpAndSettle();
    expect(repo.updates.last.weightKg, 62.5);
    // Toques rápidos acumulam a partir do valor otimista.
    await tester.tap(
      find.descendant(of: weight, matching: find.byIcon(Icons.add)),
    );
    await tester.pumpAndSettle();
    expect(repo.updates.last.weightKg, 65);

    final reps = find.byKey(const ValueKey('reps-a'));
    await tester.tap(
      find.descendant(of: reps, matching: find.byIcon(Icons.remove)),
    );
    await tester.pumpAndSettle();
    expect(repo.updates.last.reps, 9);

    await tester.tap(find.byKey(const ValueKey('done-a')));
    await tester.pumpAndSettle();
    expect(repo.updates.last.completed, isTrue);
    expect(repo.updates.last.weightKg, 65);
    expect(find.text('1/2 séries'), findsOneWidget);
  });

  testWidgets('editar peso digitando o valor', (tester) async {
    await pump(tester);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('weight-b')),
        matching: find.text('60'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '72,5');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(repo.updates.last.weightKg, 72.5);
  });

  testWidgets(
    'concluir treino com série concluída pede confirmação e conclui a sessão',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(),
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const WorkoutSessionPage(sessionId: 's1'),
                  ),
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      // Conclui uma série para permitir a conclusão do treino
      await tester.tap(find.byKey(const ValueKey('done-a')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('finish-session')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('1 série(s) não concluída(s)'),
        findsOneWidget,
      );

      await tester.tap(find.text('Concluir'));
      await tester.pumpAndSettle();
      expect(repo.completed, isTrue);
      // Volta para a tela anterior após concluir.
      expect(find.byType(WorkoutSessionPage), findsNothing);
      expect(find.text('abrir'), findsOneWidget);
    },
  );

  testWidgets(
    'ao tentar concluir sem séries, exibe diálogo de bloqueio e permite continuar treino',
    (tester) async {
      await pump(tester);

      await tester.tap(find.byKey(const ValueKey('finish-session')));
      await tester.pumpAndSettle();

      expect(find.text('Treino sem séries'), findsOneWidget);
      expect(
        find.text(
          'É necessário concluir ao menos uma série para salvar o treino.',
        ),
        findsOneWidget,
      );
      expect(find.text('Continuar treino'), findsOneWidget);
      expect(find.text('Descartar treino'), findsOneWidget);

      await tester.tap(find.text('Continuar treino'));
      await tester.pumpAndSettle();

      expect(repo.completed, isFalse);
      expect(repo.discarded, isFalse);
      expect(find.text('Treino sem séries'), findsNothing);
      expect(find.byType(WorkoutSessionPage), findsOneWidget);
    },
  );

  testWidgets(
    'ao tentar concluir sem séries e escolher descartar, descarta sessão e sai da tela',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(),
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const WorkoutSessionPage(sessionId: 's1'),
                  ),
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('finish-session')));
      await tester.pumpAndSettle();

      expect(find.text('Treino sem séries'), findsOneWidget);

      await tester.tap(find.text('Descartar treino'));
      await tester.pump();
      expect(find.text('Treino descartado'), findsOneWidget);
      await tester.pumpAndSettle();

      expect(repo.discarded, isTrue);
      expect(repo.completed, isFalse);
      expect(find.byType(WorkoutSessionPage), findsNothing);
      expect(find.text('abrir'), findsOneWidget);
    },
  );

  group('cronômetro de descanso (#41)', () {
    String label(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('rest-timer-label')))
        .data!;

    testWidgets(
      'Verificação #41: concluir série → timer inicia → zerar mostra alerta',
      (tester) async {
        await prefs.setInt('rest_timer_seconds', 30);
        await pump(tester);
        expect(label(tester), 'Descanso · 0:30');

        await tester.tap(find.byKey(const ValueKey('done-a')));
        await tester.pump();
        expect(label(tester), '0:30');
        expect(notifications.calls, containsAll(['schedule', 'permission']));

        await elapse(tester, const Duration(seconds: 10));
        expect(label(tester), '0:20');

        await elapse(tester, const Duration(seconds: 20));
        // Alerta visual + sonoro (notificação imediata).
        expect(label(tester), 'Descanso concluído!');
        expect(find.byIcon(Icons.alarm_on), findsOneWidget);
        expect(notifications.calls.last, 'show:Descanso concluído');

        await tester.tap(find.byKey(const ValueKey('rest-dismiss')));
        await tester.pump();
        expect(label(tester), 'Descanso · 0:30');
      },
    );

    testWidgets('iniciar, pausar, retomar e parar manualmente', (tester) async {
      await pump(tester);
      expect(label(tester), 'Descanso · 1:30'); // padrão 90 s

      await tester.tap(find.byKey(const ValueKey('rest-start')));
      await tester.pump();
      await elapse(tester, const Duration(seconds: 5));
      expect(label(tester), '1:25');

      await tester.tap(find.byKey(const ValueKey('rest-pause')));
      await tester.pump();
      expect(label(tester), 'Pausado · 1:25');
      expect(notifications.calls.last, 'cancel');
      // Pausado não corre.
      await elapse(tester, const Duration(seconds: 10));
      expect(label(tester), 'Pausado · 1:25');

      await tester.tap(find.byKey(const ValueKey('rest-resume')));
      await tester.pump();
      await elapse(tester, const Duration(seconds: 5));
      expect(label(tester), '1:20');

      await tester.tap(find.byKey(const ValueKey('rest-stop')));
      await tester.pump();
      expect(label(tester), 'Descanso · 1:30');
      expect(notifications.calls.where((c) => c.startsWith('show')), isEmpty);
    });

    testWidgets('não inicia sozinho com a opção desligada', (tester) async {
      await prefs.setBool('rest_timer_auto_start', false);
      await pump(tester);

      await tester.tap(find.byKey(const ValueKey('done-a')));
      await tester.pump();
      expect(label(tester), 'Descanso · 1:30');
      expect(notifications.calls, isEmpty);
    });

    testWidgets('alterar peso de série já concluída não reinicia o timer', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('done-a')));
      await tester.pump();
      await elapse(tester, const Duration(seconds: 10));

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('weight-a')),
          matching: find.byIcon(Icons.add),
        ),
      );
      await tester.pump();
      expect(label(tester), '1:20');
    });
  });

  test('configuração limita o tempo a 30–180 s', () async {
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    final settings = container.read(restTimerSettingsProvider.notifier);

    await settings.setSeconds(10);
    expect(container.read(restTimerSettingsProvider).seconds, 30);
    await settings.setSeconds(500);
    expect(container.read(restTimerSettingsProvider).seconds, 180);
    await settings.setSeconds(120);
    expect(prefs.getInt('rest_timer_seconds'), 120);
  });

  group('sugestão da IA (cartão e "Aplicar nas séries")', () {
    final aiButton = find.byKey(const ValueKey('ai-suggestion-btn-bench'));
    final applyButton = find.text('Aplicar nas séries');

    Future<void> pumpWithAi(
      WidgetTester tester,
      _SpyLoadSuggestionRepository spy, {
      ThemeData? theme,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides(),
            loadSuggestionRepositoryProvider.overrideWithValue(spy),
          ],
          child: MaterialApp(
            theme: theme,
            home: const WorkoutSessionPage(sessionId: 's1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> openSheet(WidgetTester tester) async {
      await tester.tap(aiButton);
      await tester.pumpAndSettle();
    }

    void replaceSession({
      DateTime? completedAt,
      String name = 'Supino reto',
      List<SessionSet>? previousSets,
      required List<SessionSet> Function(List<SessionSet>) sets,
    }) {
      final session = repo.session;
      final exercise = session.exercises.single;
      repo.session = WorkoutSessionEntity(
        id: session.id,
        userId: session.userId,
        templateName: session.templateName,
        startedAt: session.startedAt,
        completedAt: completedAt,
        exercises: [
          SessionExercise(
            exerciseId: exercise.exerciseId,
            exerciseName: name,
            previousSets: previousSets ?? exercise.previousSets,
            sets: sets(exercise.sets),
          ),
        ],
      );
    }

    testWidgets('sem histórico não mostra linha nem volume anterior', (
      tester,
    ) async {
      replaceSession(previousSets: const [], sets: (s) => s);
      await pumpWithAi(tester, _SpyLoadSuggestionRepository());

      expect(find.textContaining('Última sessão'), findsNothing);
      expect(find.textContaining('Primeira vez'), findsNothing);
      expect(find.byKey(const ValueKey('previous-volume-bench')), findsNothing);
    });

    testWidgets('só chama a IA ao tocar no ícone, uma única vez', (
      tester,
    ) async {
      final spy = _SpyLoadSuggestionRepository();
      await pumpWithAi(tester, spy);

      expect(find.byTooltip('Sugestão da IA'), findsOneWidget);
      expect(find.text('Sugestão da IA'), findsNothing);
      expect(spy.calls, isEmpty);

      // Interagir com séries (reconstrói a tela) não dispara chamada.
      await tester.tap(find.byKey(const ValueKey('done-a')));
      await tester.pumpAndSettle();
      expect(spy.calls, isEmpty);

      await openSheet(tester);
      expect(spy.calls, [('u1', 'bench')]);
      expect(find.text('Pode aumentar a carga'), findsOneWidget);
      expect(find.text('Suba 2,5 kg na próxima série.'), findsOneWidget);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await openSheet(tester);
      expect(spy.calls, hasLength(1));
    });

    testWidgets('"Aplicar" altera só as séries pendentes, sem concluí-las', (
      tester,
    ) async {
      replaceSession(
        sets: (sets) => [
          sets[0].copyWith(completed: true),
          sets[1],
          const SessionSet(
            id: 'c',
            sessionId: 's1',
            exerciseId: 'bench',
            setNumber: 3,
          ),
        ],
      );
      await pumpWithAi(tester, _SpyLoadSuggestionRepository());
      await openSheet(tester);

      await tester.tap(applyButton);
      await tester.pumpAndSettle();

      expect(applyButton, findsNothing);
      expect(
        find.text('Sugestão aplicada nas séries pendentes.'),
        findsOneWidget,
      );
      expect(repo.updates.map((s) => s.id), ['b', 'c']);
      for (final s in repo.updates) {
        expect((s.weightKg, s.reps, s.completed), (62.5, 12, false));
      }
      final done = repo.session.exercises.single.sets.first;
      expect((done.weightKg, done.reps, done.completed), (60.0, 10, true));
      for (final id in ['b', 'c']) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('weight-$id')),
            matching: find.text('62.5'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(ValueKey('reps-$id')),
            matching: find.text('12'),
          ),
          findsOneWidget,
        );
      }
      // Aplicar não conclui série, logo não inicia o descanso.
      expect(notifications.calls, isEmpty);
    });

    for (final (weight, reps, expected) in [
      (62.5, null, (62.5, 10)),
      (null, 12, (60.0, 12)),
    ]) {
      testWidgets('aplica só o valor sugerido ($weight, $reps)', (
        tester,
      ) async {
        await pumpWithAi(
          tester,
          _SpyLoadSuggestionRepository(nextWeightKg: weight, nextReps: reps),
        );
        await openSheet(tester);
        await tester.tap(applyButton);
        await tester.pumpAndSettle();

        expect(repo.updates, hasLength(2));
        for (final s in repo.updates) {
          expect((s.weightKg, s.reps), expected);
        }
      });
    }

    testWidgets('falha ao gravar mostra erro, reverte e não confirma', (
      tester,
    ) async {
      repo.failUpdates = true;
      await pumpWithAi(tester, _SpyLoadSuggestionRepository());
      await openSheet(tester);
      await tester.tap(applyButton);
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.text('Sugestão aplicada nas séries pendentes.'),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('weight-a')),
          matching: find.text('60'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('sessão concluída mantém o ícone, sem botão de aplicar', (
      tester,
    ) async {
      replaceSession(completedAt: DateTime(2026, 11, 25, 11), sets: (s) => s);
      await pumpWithAi(tester, _SpyLoadSuggestionRepository());
      expect(find.byTooltip('Substituir exercício'), findsNothing);

      await openSheet(tester);
      expect(find.text('Pode aumentar a carga'), findsOneWidget);
      expect(applyButton, findsNothing);
    });

    testWidgets('sem série pendente não há botão de aplicar', (tester) async {
      replaceSession(
        sets: (sets) => [for (final s in sets) s.copyWith(completed: true)],
      );
      await pumpWithAi(tester, _SpyLoadSuggestionRepository());
      await openSheet(tester);

      expect(find.text('Pode aumentar a carga'), findsOneWidget);
      expect(applyButton, findsNothing);
    });

    testWidgets('sem valores sugeridos não há botão de aplicar', (
      tester,
    ) async {
      await pumpWithAi(
        tester,
        _SpyLoadSuggestionRepository(nextWeightKg: null, nextReps: null),
      );
      await openSheet(tester);

      expect(find.text('Pode aumentar a carga'), findsOneWidget);
      expect(applyButton, findsNothing);
    });

    for (final theme in [AppTheme.light, AppTheme.dark]) {
      testWidgets('nome longo quebra linha em 360 dp (${theme.brightness})', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const name =
            'Supino inclinado com halteres no banco ajustável pegada neutra';
        replaceSession(
          name: name,
          previousSets: const [
            SessionSet(
              id: 'p1',
              sessionId: 's0',
              exerciseId: 'bench',
              setNumber: 1,
              weightKg: 999.5,
              reps: 1000,
              completed: true,
            ),
          ],
          sets: (sets) => [
            sets[0].copyWith(weightKg: 999.5, reps: 1000, completed: true),
            sets[1],
          ],
        );

        await pumpWithAi(tester, _SpyLoadSuggestionRepository(), theme: theme);
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.text(name)).height, greaterThan(40));
        // O nome mantém largura útil ao lado dos ícones e dos volumes.
        expect(tester.getSize(find.text(name)).width, greaterThan(90));
        for (final key in ['volume-bench', 'previous-volume-bench']) {
          expect(
            tester.getRect(find.byKey(ValueKey(key))).right,
            lessThanOrEqualTo(360),
          );
        }
        expect(find.text('anterior: 999.500 kg'), findsOneWidget);

        await openSheet(tester);
        expect(tester.takeException(), isNull);
        expect(applyButton, findsOneWidget);
      });
    }
  });
}
