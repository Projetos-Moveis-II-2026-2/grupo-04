import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:olimpus/core/ai/ai_response_cache.dart';
import 'package:olimpus/core/database/exercise_uuid_resolver.dart';
import 'package:olimpus/core/utils/uuid_v4.dart';
import 'package:olimpus/features/workout/data/datasources/ai_datasource.dart';
import 'package:olimpus/features/workout/data/repositories/load_suggestion_repository_impl.dart';
import 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockAiDatasource extends Mock implements AiDatasource {}

class _MockUuidResolver extends Mock implements IExerciseUuidResolver {}

void main() {
  late _MockAiDatasource datasource;
  late _MockUuidResolver resolver;
  late SharedPreferencesAiResponseCache cache;
  late DateTime clock;
  late int flushCalls;
  late bool failFlush;
  late LoadSuggestionRepositoryImpl repository;

  const userId = 'user-1';
  final exerciseUuid = UuidV4.generate();

  const sampleSuggestion = LoadSuggestion(
    suggestIncrease: true,
    recommendation: 'Você completou todas as reps. Aumente 2,5 kg.',
    nextWeightKg: 62.5,
    nextReps: 10,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    datasource = _MockAiDatasource();
    resolver = _MockUuidResolver();
    cache = SharedPreferencesAiResponseCache(prefs);
    clock = DateTime.utc(2026, 11, 20, 10, 0);
    flushCalls = 0;
    failFlush = false;

    repository = LoadSuggestionRepositoryImpl(
      aiDatasource: datasource,
      uuidResolver: resolver,
      cache: cache,
      flushSyncQueue: () async {
        flushCalls++;
        if (failFlush) throw const SocketException('flush falhou');
      },
      now: () => clock,
    );
  });

  test('drena SyncQueue, resolve slug para UUID, chama IA e salva no cache', () async {
    when(() => resolver.resolve('3_4_Sit-Up', allowRemote: false))
        .thenAnswer((_) async => null);
    when(() => resolver.resolve('3_4_Sit-Up', allowRemote: true))
        .thenAnswer((_) async => exerciseUuid);
    when(() => datasource.getSuggestion(exerciseUuid))
        .thenAnswer((_) async => sampleSuggestion);

    final result = await repository.getSuggestion(
      userId: userId,
      exerciseId: '3_4_Sit-Up',
    );

    expect(flushCalls, 1);
    expect(result.suggestion, sampleSuggestion);
    expect(result.fromCache, isFalse);
    expect(result.fetchedAt, clock);
    expect(result.nextAvailableAt, clock.add(const Duration(days: 7)));
    verify(() => datasource.getSuggestion(exerciseUuid)).called(1);

    // Segunda chamada dentro dos 7 dias retorna cache sem chamar IA nem flush.
    clock = clock.add(const Duration(days: 3));
    final cachedResult = await repository.getSuggestion(
      userId: userId,
      exerciseId: '3_4_Sit-Up',
    );

    expect(cachedResult.fromCache, isTrue);
    expect(cachedResult.suggestion, sampleSuggestion);
    expect(cachedResult.fetchedAt, DateTime.utc(2026, 11, 20, 10, 0));
    expect(cachedResult.nextAvailableAt, DateTime.utc(2026, 11, 27, 10, 0));
    expect(flushCalls, 1);
    verifyNoMoreInteractions(datasource);
  });

  test(
    'falha ao drenar SyncQueue não quebra o fluxo da sugestão de carga',
    () async {
      failFlush = true;
      when(() => resolver.resolve(exerciseUuid, allowRemote: false))
          .thenAnswer((_) async => exerciseUuid);
      when(() => datasource.getSuggestion(exerciseUuid))
          .thenAnswer((_) async => sampleSuggestion);

      final result = await repository.getSuggestion(
        userId: userId,
        exerciseId: exerciseUuid,
      );

      expect(flushCalls, 1);
      expect(result.suggestion, sampleSuggestion);
    },
  );

  test('429 com resposta salva devolve a resposta salva com data e próxima disponibilidade do servidor', () async {
    final oldFetchedAt = DateTime.utc(2026, 11, 10, 10, 0);
    await cache.write(
      namespace: LoadSuggestionRepositoryImpl.cacheNamespace,
      userId: userId,
      exerciseId: exerciseUuid,
      data: sampleSuggestion.toJson(),
      fetchedAt: oldFetchedAt,
      nextAvailableAt: oldFetchedAt.add(const Duration(days: 7)),
    );

    // Relógio além dos 7 dias locais, mas o servidor devolve 429 com nova data.
    final serverNextAt = DateTime.utc(2026, 11, 25, 15, 0);
    when(() => resolver.resolve(exerciseUuid, allowRemote: false))
        .thenAnswer((_) async => exerciseUuid);
    when(() => datasource.getSuggestion(exerciseUuid))
        .thenThrow(SuggestionRateLimited(serverNextAt));

    final result = await repository.getSuggestion(
      userId: userId,
      exerciseId: exerciseUuid,
    );

    expect(result.fromCache, isTrue);
    expect(result.suggestion, sampleSuggestion);
    expect(result.fetchedAt, oldFetchedAt);
    expect(result.nextAvailableAt, serverNextAt);
  });

  test(
    '429 sem resposta salva lança LoadSuggestionException.rateLimited com data',
    () async {
      final serverNextAt = DateTime.utc(2026, 11, 27, 0, 0);
      when(() => resolver.resolve(exerciseUuid, allowRemote: false))
          .thenAnswer((_) async => exerciseUuid);
      when(() => datasource.getSuggestion(exerciseUuid))
          .thenThrow(SuggestionRateLimited(serverNextAt));

      await expectLater(
        repository.getSuggestion(userId: userId, exerciseId: exerciseUuid),
        throwsA(
          isA<LoadSuggestionException>()
              .having(
                (e) => e.kind,
                'kind',
                LoadSuggestionErrorKind.rateLimited,
              )
              .having(
                (e) => e.nextAvailableAt,
                'nextAvailableAt',
                serverNextAt,
              ),
        ),
      );
    },
  );

  test('404 vira LoadSuggestionErrorKind.noHistory', () async {
    when(() => resolver.resolve(exerciseUuid, allowRemote: false))
        .thenAnswer((_) async => exerciseUuid);
    when(() => datasource.getSuggestion(exerciseUuid)).thenThrow(
      const FunctionException(
        status: 404,
        details: {'error': 'sem histórico para este exercício'},
      ),
    );

    await expectLater(
      repository.getSuggestion(userId: userId, exerciseId: exerciseUuid),
      throwsA(
        isA<LoadSuggestionException>().having(
          (e) => e.kind,
          'kind',
          LoadSuggestionErrorKind.noHistory,
        ),
      ),
    );
  });

  test(
    'erro de rede (SocketException) vira LoadSuggestionErrorKind.offline',
    () async {
      when(() => resolver.resolve(exerciseUuid, allowRemote: false))
          .thenAnswer((_) async => exerciseUuid);
      when(() => datasource.getSuggestion(exerciseUuid))
          .thenThrow(const SocketException('Failed host lookup'));

      await expectLater(
        repository.getSuggestion(userId: userId, exerciseId: exerciseUuid),
        throwsA(
          isA<LoadSuggestionException>().having(
            (e) => e.kind,
            'kind',
            LoadSuggestionErrorKind.offline,
          ),
        ),
      );
    },
  );

  test('503 e 500 viram LoadSuggestionErrorKind.unavailable', () async {
    when(() => resolver.resolve(exerciseUuid, allowRemote: false))
        .thenAnswer((_) async => exerciseUuid);

    for (final status in [503, 500]) {
      when(() => datasource.getSuggestion(exerciseUuid)).thenThrow(
        FunctionException(status: status, details: const {'error': 'boom'}),
      );

      await expectLater(
        repository.getSuggestion(userId: userId, exerciseId: exerciseUuid),
        throwsA(
          isA<LoadSuggestionException>().having(
            (e) => e.kind,
            'kind',
            LoadSuggestionErrorKind.unavailable,
          ),
        ),
      );
    }
  });

  test(
    'cache é isolado por usuário: outro usuário não recebe sugestão salva',
    () async {
      await cache.write(
        namespace: LoadSuggestionRepositoryImpl.cacheNamespace,
        userId: 'user-A',
        exerciseId: exerciseUuid,
        data: sampleSuggestion.toJson(),
        fetchedAt: clock,
      );

      when(() => resolver.resolve(exerciseUuid, allowRemote: false))
          .thenAnswer((_) async => exerciseUuid);
      when(() => datasource.getSuggestion(exerciseUuid)).thenThrow(
        const FunctionException(status: 404, details: {'error': 'no history'}),
      );

      await expectLater(
        repository.getSuggestion(userId: 'user-B', exerciseId: exerciseUuid),
        throwsA(
          isA<LoadSuggestionException>().having(
            (e) => e.kind,
            'kind',
            LoadSuggestionErrorKind.noHistory,
          ),
        ),
      );
    },
  );
}
