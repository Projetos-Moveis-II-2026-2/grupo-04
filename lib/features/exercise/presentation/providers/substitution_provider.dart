import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:olimpus/core/ai/ai_providers.dart';
import 'package:olimpus/core/ai/ai_response_cache.dart';
import 'package:olimpus/core/database/exercise_uuid_resolver.dart';
import 'package:olimpus/core/database/sync/sync_providers.dart';
import 'package:olimpus/core/providers.dart';
import 'package:olimpus/features/exercise/data/datasources/exercise_local_datasource.dart';
import 'package:olimpus/features/exercise/data/datasources/substitute_datasource.dart';
import 'package:olimpus/features/exercise/data/repositories/substitute_repository_impl.dart';
import 'package:olimpus/features/exercise/domain/repositories/i_substitute_repository.dart';
import 'package:olimpus/features/workout/presentation/providers/workout_template_providers.dart';

class InMemoryAiResponseCache implements IAiResponseCache {
  final Map<String, CachedAiResponse> _storage = {};

  @override
  CachedAiResponse? read({
    required String namespace,
    required String userId,
    required String exerciseId,
  }) => _storage['$namespace:$userId:$exerciseId'];

  @override
  Future<void> write({
    required String namespace,
    required String userId,
    required String exerciseId,
    required Map<String, dynamic> data,
    required DateTime fetchedAt,
    DateTime? nextAvailableAt,
  }) async {
    final utcFetchedAt = fetchedAt.toUtc();
    _storage['$namespace:$userId:$exerciseId'] = CachedAiResponse(
      data: data,
      fetchedAt: utcFetchedAt,
      nextAvailableAt:
          nextAvailableAt?.toUtc() ??
          utcFetchedAt.add(SharedPreferencesAiResponseCache.defaultTtl),
    );
  }

  @override
  Future<void> remove({
    required String namespace,
    required String userId,
    required String exerciseId,
  }) async {
    _storage.remove('$namespace:$userId:$exerciseId');
  }
}

final substituteDatasourceProvider = Provider<SubstituteDatasource>((ref) {
  return SubstituteDatasource(ref.watch(supabaseClientProvider));
});

final substituteRepositoryProvider = Provider<ISubstituteRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final datasource = ref.watch(substituteDatasourceProvider);

  IExerciseUuidResolver uuidResolver;
  try {
    uuidResolver = ref.watch(exerciseUuidResolverProvider);
  } on Object {
    uuidResolver = ExerciseUuidResolver(db);
  }

  IAiResponseCache cache;
  try {
    cache = ref.watch(aiResponseCacheProvider);
  } on Object {
    cache = InMemoryAiResponseCache();
  }

  return SubstituteRepositoryImpl(
    datasource: datasource,
    localDataSource: ExerciseLocalDataSource(db),
    db: db,
    uuidResolver: uuidResolver,
    cache: cache,
    defaultUserId: 'local-user',
    ensureCatalogSynced: () async {
      try {
        await ref.read(workoutTemplateRepositoryProvider).ensureCatalogSynced();
      } on Object {
        // Fallback silencioso em testes unitários
      }
    },
  );
});

/// Substituições do exercício: tenta catálogo (RPC); se vier vazia,
/// cai no fallback da IA (com rate limit e cache).
///
/// Resolve o nome em pt-BR no catálogo local usando id ou externalId.
final substitutesProvider = FutureProvider.autoDispose
    .family<List<SubstituteSuggestion>, String>((ref, exerciseId) async {
      final repository = ref.watch(substituteRepositoryProvider);
      return repository.getSubstitutes(exerciseId: exerciseId);
    });

/// Estados para a solicitação da IA sob demanda no Bottom Sheet.
sealed class SubstituteAiState extends Equatable {
  const SubstituteAiState();

  @override
  List<Object?> get props => [];
}

final class SubstituteAiIdle extends SubstituteAiState {
  const SubstituteAiIdle();
}

final class SubstituteAiLoading extends SubstituteAiState {
  const SubstituteAiLoading();
}

final class SubstituteAiData extends SubstituteAiState {
  const SubstituteAiData(this.suggestions);

  final List<SubstituteSuggestion> suggestions;

  @override
  List<Object?> get props => [suggestions];
}

final class SubstituteAiError extends SubstituteAiState {
  const SubstituteAiError(this.message);

  final String message;

  @override
  List<Object?> get props => [message];
}

class SubstituteAiNotifier extends Notifier<SubstituteAiState> {
  SubstituteAiNotifier(this.exerciseId);

  final String exerciseId;

  @override
  SubstituteAiState build() {
    final repo = ref.watch(substituteRepositoryProvider);
    final cached = repo.getCachedAiSubstitutes(exerciseId: exerciseId);
    if (cached != null && cached.isNotEmpty) {
      return SubstituteAiData(cached);
    }
    return const SubstituteAiIdle();
  }

  Future<void> request() async {
    if (state is SubstituteAiLoading) return;
    state = const SubstituteAiLoading();
    try {
      final repo = ref.read(substituteRepositoryProvider);
      final results = await repo.getAiSubstitutes(exerciseId: exerciseId);
      if (!ref.mounted) return;
      state = SubstituteAiData(results);
    } on SubstituteException catch (e) {
      if (!ref.mounted) return;
      state = SubstituteAiError(e.userMessage);
    } on Object {
      if (!ref.mounted) return;
      state = const SubstituteAiError(
        'Assistente de IA temporariamente indisponível. Tente novamente mais tarde.',
      );
    }
  }
}

final substituteAiProvider =
    NotifierProvider.family<SubstituteAiNotifier, SubstituteAiState, String>(
      SubstituteAiNotifier.new,
    );
