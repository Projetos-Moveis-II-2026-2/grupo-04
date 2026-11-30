import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:olimpus/core/ai/ai_providers.dart';
import 'package:olimpus/core/database/sync/sync_providers.dart';
import 'package:olimpus/core/providers.dart';
import 'package:olimpus/features/auth/presentation/providers/auth_providers.dart';
import 'package:olimpus/features/exercise/data/datasources/exercise_local_datasource.dart';
import 'package:olimpus/features/exercise/data/datasources/substitute_datasource.dart';
import 'package:olimpus/features/exercise/data/repositories/substitute_repository_impl.dart';
import 'package:olimpus/features/exercise/domain/repositories/i_substitute_repository.dart';
import 'package:olimpus/features/workout/presentation/providers/workout_template_providers.dart';

export 'package:olimpus/features/exercise/data/datasources/substitute_datasource.dart'
    show
        SubstituteSuggestion,
        SubstituteException,
        SubstituteErrorKind,
        SubstituteRateLimited;

final substituteDatasourceProvider = Provider<SubstituteDatasource>((ref) {
  return SubstituteDatasource(ref.watch(supabaseClientProvider));
});

final substituteRepositoryProvider = Provider<ISubstituteRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final datasource = ref.watch(substituteDatasourceProvider);
  final uuidResolver = ref.watch(exerciseUuidResolverProvider);
  final cache = ref.watch(aiResponseCacheProvider);
  final currentUser = ref.watch(currentUserProvider);

  return SubstituteRepositoryImpl(
    datasource: datasource,
    localDataSource: ExerciseLocalDataSource(db),
    db: db,
    uuidResolver: uuidResolver,
    cache: cache,
    defaultUserId: currentUser?.id ?? 'local-user',
    ensureCatalogSynced: () async {
      try {
        await ref.read(workoutTemplateRepositoryProvider).ensureCatalogSynced();
      } on Object catch (e) {
        debugPrint('ensureCatalogSynced falhou: $e');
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
      final userId = ref.watch(currentUserProvider)?.id;
      return repository.getSubstitutes(exerciseId: exerciseId, userId: userId);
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
    final userId = ref.watch(currentUserProvider)?.id;
    final cached = repo.getCachedAiSubstitutes(
      exerciseId: exerciseId,
      userId: userId,
    );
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
      final userId = ref.read(currentUserProvider)?.id;
      final results = await repo.getAiSubstitutes(
        exerciseId: exerciseId,
        userId: userId,
      );
      if (!ref.mounted) return;
      if (results.isEmpty) {
        state = const SubstituteAiError(
          'Nenhuma sugestão encontrada no catálogo para este exercício.',
        );
        return;
      }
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

final substituteAiProvider = NotifierProvider.autoDispose
    .family<SubstituteAiNotifier, SubstituteAiState, String>(
      SubstituteAiNotifier.new,
    );
