import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:olimpus/core/ai/ai_providers.dart';
import 'package:olimpus/core/database/sync/sync_providers.dart';
import 'package:olimpus/core/providers.dart';
import 'package:olimpus/features/workout/data/datasources/ai_datasource.dart';
import 'package:olimpus/features/workout/data/repositories/load_suggestion_repository_impl.dart';
import 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart';
import 'package:olimpus/features/workout/domain/repositories/i_load_suggestion_repository.dart';
import 'package:olimpus/features/workout/domain/usecases/get_load_suggestion.dart';

/// Chave por usuário e exercício para isolar o estado da sugestão na UI.
typedef LoadSuggestionKey = ({String userId, String exerciseId});

// ── DI (Datasource → Repository → UseCase) ──

final aiDatasourceProvider = Provider<AiDatasource>((ref) {
  return AiDatasource(ref.watch(supabaseClientProvider));
});

final loadSuggestionRepositoryProvider = Provider<ILoadSuggestionRepository>((
  ref,
) {
  return LoadSuggestionRepositoryImpl(
    aiDatasource: ref.watch(aiDatasourceProvider),
    uuidResolver: ref.watch(exerciseUuidResolverProvider),
    cache: ref.watch(aiResponseCacheProvider),
    flushSyncQueue: () => ref.read(syncQueueServiceProvider).processQueue(),
  );
});

final getLoadSuggestionUseCaseProvider = Provider<GetLoadSuggestion>((ref) {
  return GetLoadSuggestion(ref.watch(loadSuggestionRepositoryProvider));
});

// ── Estado sob demanda ──

sealed class LoadSuggestionState extends Equatable {
  const LoadSuggestionState();

  @override
  List<Object?> get props => const [];
}

final class LoadSuggestionIdle extends LoadSuggestionState {
  const LoadSuggestionIdle();
}

final class LoadSuggestionLoading extends LoadSuggestionState {
  const LoadSuggestionLoading();
}

final class LoadSuggestionData extends LoadSuggestionState {
  const LoadSuggestionData(this.result);

  final LoadSuggestionResult result;

  @override
  List<Object?> get props => [result];
}

final class LoadSuggestionError extends LoadSuggestionState {
  const LoadSuggestionError({required this.kind, this.nextAvailableAt});

  final LoadSuggestionErrorKind kind;
  final DateTime? nextAvailableAt;

  @override
  List<Object?> get props => [kind, nextAvailableAt];
}

/// Controla a solicitação sob demanda da sugestão de carga por exercício.
///
/// Começa sempre em [LoadSuggestionIdle] e só invoca o caso de uso quando
/// [request] é chamado explicitamente pelo usuário — nunca ao montar, rolar
/// a lista ou reconstruir o widget.
class LoadSuggestionNotifier extends Notifier<LoadSuggestionState> {
  LoadSuggestionNotifier(this.key);

  final LoadSuggestionKey key;

  @override
  LoadSuggestionState build() => const LoadSuggestionIdle();

  Future<void> request() async {
    if (state is LoadSuggestionLoading) return;
    state = const LoadSuggestionLoading();
    try {
      final result = await ref.read(getLoadSuggestionUseCaseProvider)(
        userId: key.userId,
        exerciseId: key.exerciseId,
      );
      if (!ref.mounted) return;
      state = LoadSuggestionData(result);
    } on LoadSuggestionException catch (error) {
      if (!ref.mounted) return;
      state = LoadSuggestionError(
        kind: error.kind,
        nextAvailableAt: error.nextAvailableAt,
      );
    } on Object {
      if (!ref.mounted) return;
      state = const LoadSuggestionError(
        kind: LoadSuggestionErrorKind.unavailable,
      );
    }
  }
}

final suggestionProvider =
    NotifierProvider.family<
      LoadSuggestionNotifier,
      LoadSuggestionState,
      LoadSuggestionKey
    >(LoadSuggestionNotifier.new);
