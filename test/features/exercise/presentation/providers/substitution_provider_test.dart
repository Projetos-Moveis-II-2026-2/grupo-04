import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:olimpus/core/ai/ai_providers.dart';
import 'package:olimpus/core/ai/ai_response_cache.dart';
import 'package:olimpus/core/database/app_database.dart';
import 'package:olimpus/core/database/exercise_uuid_resolver.dart';
import 'package:olimpus/core/database/sync/sync_providers.dart';
import 'package:olimpus/core/providers.dart';
import 'package:olimpus/features/exercise/data/datasources/exercise_local_datasource.dart';
import 'package:olimpus/features/exercise/data/datasources/substitute_datasource.dart';
import 'package:olimpus/features/exercise/presentation/providers/substitution_provider.dart';
import 'package:olimpus/features/exercise/presentation/widgets/substitution_sheet.dart';

class _MockSubstituteDatasource extends Mock implements SubstituteDatasource {}

class _FakeCache implements IAiResponseCache {
  @override
  CachedAiResponse? read({
    required String namespace,
    required String userId,
    required String exerciseId,
  }) => null;

  @override
  Future<void> write({
    required String namespace,
    required String userId,
    required String exerciseId,
    required Map<String, dynamic> data,
    required DateTime fetchedAt,
    DateTime? nextAvailableAt,
  }) async {}

  @override
  Future<void> remove({
    required String namespace,
    required String userId,
    required String exerciseId,
  }) async {}
}

void main() {
  late AppDatabase db;
  late _MockSubstituteDatasource mockDatasource;
  late _FakeCache fakeCache;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    mockDatasource = _MockSubstituteDatasource();
    fakeCache = _FakeCache();

    await ExerciseLocalDataSource(db).insertExercises([
      ExerciseLibraryTableCompanion.insert(
        id: 'Dumbbell_Bench_Press',
        externalId: 'Dumbbell_Bench_Press',
        name: 'Supino Reto com Halteres',
        updatedAt: DateTime(2026, 9, 16),
      ),
    ]);
  });

  tearDown(() async {
    await db.close();
  });

  test('substitutesProvider resolve nome em pt-BR via external_id e mantém fallback', () async {
    when(() => mockDatasource.getCatalogSubstitutes('ex-uuid-1')).thenAnswer(
      (_) async => const [
        SubstituteSuggestion(
          id: 'supabase-uuid-123',
          externalId: 'Dumbbell_Bench_Press',
          name: 'Dumbbell Bench Press',
          equipment: 'dumbbell',
          imageUrl: null,
        ),
        SubstituteSuggestion(
          id: 'supabase-uuid-999',
          externalId: 'Unknown_Exercise',
          name: 'Unknown Exercise',
          equipment: 'cable',
          imageUrl: null,
        ),
      ],
    );

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        substituteDatasourceProvider.overrideWithValue(mockDatasource),
        exerciseUuidResolverProvider.overrideWithValue(
          ExerciseUuidResolver(db),
        ),
        aiResponseCacheProvider.overrideWithValue(fakeCache),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      substitutesProvider('ex-uuid-1').future,
    );

    expect(result, hasLength(2));
    expect(result[0].name, 'Supino Reto com Halteres');
    expect(result[1].name, 'Unknown Exercise');
  });

  testWidgets(
    'showSubstitutionSheet exibe equipamento e nome traduzidos em pt-BR',
    (tester) async {
      when(() => mockDatasource.getCatalogSubstitutes('ex-uuid-1')).thenAnswer(
        (_) async => const [
          SubstituteSuggestion(
            id: 'supabase-uuid-123',
            externalId: 'Dumbbell_Bench_Press',
            name: 'Dumbbell Bench Press',
            equipment: 'dumbbell',
            imageUrl: null,
            reason: 'Alternativa equivalente para peitoral.',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            substituteDatasourceProvider.overrideWithValue(mockDatasource),
            exerciseUuidResolverProvider.overrideWithValue(
              ExerciseUuidResolver(db),
            ),
            aiResponseCacheProvider.overrideWithValue(fakeCache),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () =>
                        showSubstitutionSheet(context, ref, 'ex-uuid-1'),
                    child: const Text('Abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();

      expect(find.text('Supino Reto com Halteres'), findsOneWidget);
      expect(find.text('Halter'), findsOneWidget);
      expect(find.text('Dumbbell Bench Press'), findsNothing);
      expect(find.text('dumbbell'), findsNothing);
    },
  );

  test('SubstituteAiNotifier transiciona para erro com mensagem pt-BR quando IA retorna vazia', () async {
    const validUuid = '11111111-1111-4111-8111-111111111111';
    when(() => mockDatasource.getAiSubstitutes(validUuid))
        .thenAnswer((_) async => const []);

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        substituteDatasourceProvider.overrideWithValue(mockDatasource),
        exerciseUuidResolverProvider.overrideWithValue(
          ExerciseUuidResolver(db),
        ),
        aiResponseCacheProvider.overrideWithValue(fakeCache),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(substituteAiProvider(validUuid).notifier);
    expect(
      container.read(substituteAiProvider(validUuid)),
      const SubstituteAiIdle(),
    );

    await notifier.request();

    final state = container.read(substituteAiProvider(validUuid));
    expect(
      state,
      const SubstituteAiError(
        'Nenhuma sugestão encontrada no catálogo para este exercício.',
      ),
    );
  });
}
