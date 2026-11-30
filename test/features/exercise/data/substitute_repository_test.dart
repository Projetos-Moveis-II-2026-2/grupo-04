import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:olimpus/core/ai/ai_response_cache.dart';
import 'package:olimpus/core/database/app_database.dart';
import 'package:olimpus/core/database/exercise_uuid_resolver.dart';
import 'package:olimpus/core/utils/uuid_v4.dart';
import 'package:olimpus/features/exercise/data/datasources/exercise_local_datasource.dart';
import 'package:olimpus/features/exercise/data/datasources/substitute_datasource.dart';
import 'package:olimpus/features/exercise/data/repositories/substitute_repository_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockSubstituteDatasource extends Mock implements SubstituteDatasource {}

class _MockUuidResolver extends Mock implements IExerciseUuidResolver {}

void main() {
  late AppDatabase db;
  late ExerciseLocalDataSource localDataSource;
  late _MockSubstituteDatasource datasource;
  late _MockUuidResolver uuidResolver;
  late SharedPreferencesAiResponseCache cache;
  late DateTime clock;
  late SubstituteRepositoryImpl repository;

  const userId = 'user-test-123';
  final canonicalUuid = UuidV4.generate();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    cache = SharedPreferencesAiResponseCache(prefs);

    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    localDataSource = ExerciseLocalDataSource(db);
    datasource = _MockSubstituteDatasource();
    uuidResolver = _MockUuidResolver();
    clock = DateTime.utc(2026, 11, 30, 10, 0);

    repository = SubstituteRepositoryImpl(
      datasource: datasource,
      localDataSource: localDataSource,
      db: db,
      uuidResolver: uuidResolver,
      cache: cache,
      defaultUserId: userId,
      now: () => clock,
    );

    // Insere exercício no catálogo local com tradução pt-BR
    await localDataSource.insertExercises([
      ExerciseLibraryTableCompanion.insert(
        id: 'Dumbbell_Bench_Press',
        externalId: 'Dumbbell_Bench_Press',
        name: 'Supino Reto com Halteres',
        updatedAt: DateTime(2026, 1, 1),
      ),
    ]);
  });

  tearDown(() async {
    await db.close();
  });

  group('SubstituteRepositoryImpl', () {
    test('chamada direta à IA com UUID resolvido a partir de slug', () async {
      when(() => uuidResolver.resolve('bench_press_slug', allowRemote: false))
          .thenAnswer((_) async => null);
      when(() => uuidResolver.resolve('bench_press_slug', allowRemote: true))
          .thenAnswer((_) async => canonicalUuid);

      when(() => datasource.getAiSubstitutes(canonicalUuid)).thenAnswer(
        (_) async => [
          const SubstituteSuggestion(
            id: 'matched-uuid-1',
            externalId: 'Dumbbell_Bench_Press',
            name: 'Dumbbell Bench Press',
            equipment: 'dumbbell',
            imageUrl: 'https://exemplo.com/supino.jpg',
            reason: 'Excelente alternativa com halteres.',
            isAi: true,
          ),
        ],
      );

      final result = await repository.getAiSubstitutes(
        exerciseId: 'bench_press_slug',
        userId: userId,
      );

      expect(result, hasLength(1));
      expect(result.first.id, 'matched-uuid-1');
      // Traduzido para pt-BR pelo catálogo local
      expect(result.first.name, 'Supino Reto com Halteres');
      expect(result.first.reason, 'Excelente alternativa com halteres.');
      expect(result.first.isAi, isTrue);

      verify(() => uuidResolver.resolve('bench_press_slug', allowRemote: true))
          .called(1);
      verify(() => datasource.getAiSubstitutes(canonicalUuid)).called(1);
    });

    test('cache de 7 dias: segunda chamada não consulta a rede', () async {
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: false))
          .thenAnswer((_) async => canonicalUuid);
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: true))
          .thenAnswer((_) async => canonicalUuid);

      when(() => datasource.getAiSubstitutes(canonicalUuid)).thenAnswer(
        (_) async => [
          const SubstituteSuggestion(
            id: 'sub-1',
            externalId: 'Dumbbell_Bench_Press',
            name: 'Dumbbell Bench Press',
            equipment: 'dumbbell',
            imageUrl: null,
            reason: 'Opção similar',
            isAi: true,
          ),
        ],
      );

      // Primeira chamada: vai à rede e preenche o cache
      final first = await repository.getAiSubstitutes(
        exerciseId: canonicalUuid,
        userId: userId,
      );
      expect(first, hasLength(1));
      verify(() => datasource.getAiSubstitutes(canonicalUuid)).called(1);

      // Avança o relógio em 3 dias (dentro do TTL de 7 dias)
      clock = clock.add(const Duration(days: 3));

      // Segunda chamada: vem do cache, sem tocar no datasource
      final second = await repository.getAiSubstitutes(
        exerciseId: canonicalUuid,
        userId: userId,
      );
      expect(second, hasLength(1));
      expect(second.first.name, 'Supino Reto com Halteres');
      verifyNoMoreInteractions(datasource);
    });

    test('rate limit 429 com cache salvo: retorna a resposta salva', () async {
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: false))
          .thenAnswer((_) async => canonicalUuid);
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: true))
          .thenAnswer((_) async => canonicalUuid);

      // Pré-grava resposta salva no cache
      await cache.write(
        namespace: SubstituteRepositoryImpl.cacheNamespace,
        userId: userId,
        exerciseId: canonicalUuid,
        data: {
          'substitutes': [
            {
              'id': 'saved-1',
              'external_id': 'Dumbbell_Bench_Press',
              'name': 'Dumbbell Bench Press',
              'equipment': 'dumbbell',
              'reason': 'Resposta salva no cache',
              'is_ai': true,
            },
          ],
        },
        fetchedAt: clock.subtract(const Duration(days: 8)), // expirado
        nextAvailableAt: clock.add(const Duration(days: 4)),
      );

      // Simula que a chamada remota tomou 429
      when(() => datasource.getAiSubstitutes(canonicalUuid))
          .thenThrow(SubstituteRateLimited(clock.add(const Duration(days: 4))));

      final result = await repository.getAiSubstitutes(
        exerciseId: canonicalUuid,
        userId: userId,
      );

      expect(result, hasLength(1));
      expect(result.first.id, 'saved-1');
      expect(result.first.name, 'Supino Reto com Halteres');
      expect(result.first.reason, 'Resposta salva no cache');
    });

    test(
      'rate limit 429 sem cache salvo: lança SubstituteException com data',
      () async {
        when(() => uuidResolver.resolve(canonicalUuid, allowRemote: false))
            .thenAnswer((_) async => canonicalUuid);
        when(() => uuidResolver.resolve(canonicalUuid, allowRemote: true))
            .thenAnswer((_) async => canonicalUuid);

        final nextAt = clock.add(const Duration(days: 5, hours: 2));
        when(() => datasource.getAiSubstitutes(canonicalUuid))
            .thenThrow(SubstituteRateLimited(nextAt));

        expect(
          () => repository.getAiSubstitutes(
            exerciseId: canonicalUuid,
            userId: userId,
          ),
          throwsA(
            isA<SubstituteException>()
                .having((e) => e.kind, 'kind', SubstituteErrorKind.rateLimited)
                .having((e) => e.nextAvailableAt, 'nextAvailableAt', nextAt),
          ),
        );
      },
    );

    test('erro de rede vira SubstituteException offline', () async {
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: false))
          .thenAnswer((_) async => canonicalUuid);
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: true))
          .thenAnswer((_) async => canonicalUuid);

      when(() => datasource.getAiSubstitutes(canonicalUuid))
          .thenThrow(const SocketException('Failed host lookup'));

      expect(
        () => repository.getAiSubstitutes(
          exerciseId: canonicalUuid,
          userId: userId,
        ),
        throwsA(
          isA<SubstituteException>().having(
            (e) => e.kind,
            'kind',
            SubstituteErrorKind.offline,
          ),
        ),
      );
    });

    test('catálogo vazio com resposta salva no cache não invoca a Edge Function (Item 1)', () async {
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: false))
          .thenAnswer((_) async => canonicalUuid);
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: true))
          .thenAnswer((_) async => canonicalUuid);

      // RPC find_substitutes retorna vazio (catálogo vazio)
      when(() => datasource.getCatalogSubstitutes(canonicalUuid))
          .thenAnswer((_) async => const []);

      // Salva resposta fresca no cache sob o namespace exercise_substitute
      await cache.write(
        namespace: SubstituteRepositoryImpl.cacheNamespace,
        userId: userId,
        exerciseId: canonicalUuid,
        data: {
          'substitutes': [
            {
              'id': 'cached-fallback-id',
              'external_id': 'Dumbbell_Bench_Press',
              'name': 'Dumbbell Bench Press',
              'equipment': 'dumbbell',
              'reason': 'Vindo do cache',
              'is_ai': true,
            },
          ],
        },
        fetchedAt: clock,
        nextAvailableAt: clock.add(const Duration(days: 7)),
      );

      final result = await repository.getSubstitutes(
        exerciseId: canonicalUuid,
        userId: userId,
      );

      expect(result, hasLength(1));
      expect(result.first.id, 'cached-fallback-id');
      expect(result.first.name, 'Supino Reto com Halteres');
      expect(result.first.reason, 'Vindo do cache');

      // Garante que o datasource remoto da IA NUNCA foi chamado
      verifyNever(() => datasource.getAiSubstitutes(any()));
      verify(() => datasource.getCatalogSubstitutes(canonicalUuid)).called(1);
    });

    test('cache é isolado por usuário autenticado (dois usuários distintos) (Item 2)', () async {
      const userA = 'user-alpha';
      const userB = 'user-beta';

      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: false))
          .thenAnswer((_) async => canonicalUuid);
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: true))
          .thenAnswer((_) async => canonicalUuid);

      when(() => datasource.getAiSubstitutes(canonicalUuid)).thenAnswer(
        (_) async => [
          const SubstituteSuggestion(
            id: 'ai-sub-1',
            externalId: 'Dumbbell_Bench_Press',
            name: 'Dumbbell Bench Press',
            equipment: 'dumbbell',
            imageUrl: null,
            isAi: true,
          ),
        ],
      );

      // User A consulta e popula o cache de User A
      final resA = await repository.getAiSubstitutes(
        exerciseId: canonicalUuid,
        userId: userA,
      );
      expect(resA, hasLength(1));
      verify(() => datasource.getAiSubstitutes(canonicalUuid)).called(1);

      // User B consulta para o MESMO exercício: deve ir à rede porque o cache é isolado
      final resB = await repository.getAiSubstitutes(
        exerciseId: canonicalUuid,
        userId: userB,
      );
      expect(resB, hasLength(1));
      verify(() => datasource.getAiSubstitutes(canonicalUuid)).called(1);

      // Consulta de User A novamente: vem do cache de User A sem ir à rede
      final resA2 = await repository.getAiSubstitutes(
        exerciseId: canonicalUuid,
        userId: userA,
      );
      expect(resA2, hasLength(1));
      verifyNoMoreInteractions(datasource);
    });

    test('descarta sugestões sem matched_id (id vazio) que já estão no cache local', () async {
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: false))
          .thenAnswer((_) async => canonicalUuid);
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: true))
          .thenAnswer((_) async => canonicalUuid);

      // Pré-grava cache antigo com itens com e sem matched_id
      await cache.write(
        namespace: SubstituteRepositoryImpl.cacheNamespace,
        userId: userId,
        exerciseId: canonicalUuid,
        data: {
          'substitutes': [
            {
              'id': '',
              'name': 'Exercício Fora do Catálogo',
              'equipment': 'other',
              'reason': 'Sem correspondência',
            },
            {
              'id': 'sub-valido',
              'external_id': 'Dumbbell_Bench_Press',
              'name': 'Dumbbell Bench Press',
              'equipment': 'dumbbell',
              'reason': 'Com correspondência',
            },
          ],
        },
        fetchedAt: clock,
        nextAvailableAt: clock.add(const Duration(days: 7)),
      );

      final cached = repository.getCachedAiSubstitutes(
        exerciseId: canonicalUuid,
        userId: userId,
      );
      expect(cached, isNotNull);
      expect(cached!, hasLength(1));
      expect(cached.first.id, 'sub-valido');

      final result = await repository.getAiSubstitutes(
        exerciseId: canonicalUuid,
        userId: userId,
      );
      expect(result, hasLength(1));
      expect(result.first.id, 'sub-valido');
      expect(result.first.name, 'Supino Reto com Halteres');
      verifyZeroInteractions(datasource);
    });

    test('não grava resposta vazia da IA no cache', () async {
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: false))
          .thenAnswer((_) async => canonicalUuid);
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: true))
          .thenAnswer((_) async => canonicalUuid);

      when(() => datasource.getAiSubstitutes(canonicalUuid))
          .thenAnswer((_) async => const []);

      final result = await repository.getAiSubstitutes(
        exerciseId: canonicalUuid,
        userId: userId,
      );

      expect(result, isEmpty);
      verify(() => datasource.getAiSubstitutes(canonicalUuid)).called(1);

      // Garante que nada foi gravado no cache
      final cached = repository.getCachedAiSubstitutes(
        exerciseId: canonicalUuid,
        userId: userId,
      );
      expect(cached, isNull);
    });

    test('cache que contenha apenas itens sem id é tratado como vazio e não impede chamada', () async {
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: false))
          .thenAnswer((_) async => canonicalUuid);
      when(() => uuidResolver.resolve(canonicalUuid, allowRemote: true))
          .thenAnswer((_) async => canonicalUuid);

      await cache.write(
        namespace: SubstituteRepositoryImpl.cacheNamespace,
        userId: userId,
        exerciseId: canonicalUuid,
        data: {
          'substitutes': [
            {'id': '', 'name': 'Exercício Inválido', 'matched_id': null},
          ],
        },
        fetchedAt: clock,
        nextAvailableAt: clock.add(const Duration(days: 7)),
      );

      // getCachedAiSubstitutes deve retornar null pois não há sugestões válidas
      final cached = repository.getCachedAiSubstitutes(
        exerciseId: canonicalUuid,
        userId: userId,
      );
      expect(cached, isNull);

      when(() => datasource.getAiSubstitutes(canonicalUuid)).thenAnswer(
        (_) async => [
          const SubstituteSuggestion(
            id: 'novo-id',
            externalId: 'Dumbbell_Bench_Press',
            name: 'Dumbbell Bench Press',
            equipment: 'dumbbell',
            imageUrl: null,
            isAi: true,
          ),
        ],
      );

      final result = await repository.getAiSubstitutes(
        exerciseId: canonicalUuid,
        userId: userId,
      );
      expect(result, hasLength(1));
      expect(result.first.id, 'novo-id');
      verify(() => datasource.getAiSubstitutes(canonicalUuid)).called(1);
    });
  });
}
