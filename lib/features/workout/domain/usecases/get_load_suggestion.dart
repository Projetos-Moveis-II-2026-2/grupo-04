import 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart';
import 'package:olimpus/features/workout/domain/repositories/i_load_suggestion_repository.dart';

/// Caso de uso para solicitar a sugestão de carga por IA sob demanda.
class GetLoadSuggestion {
  const GetLoadSuggestion(this._repository);

  final ILoadSuggestionRepository _repository;

  Future<LoadSuggestionResult> call({
    required String userId,
    required String exerciseId,
  }) {
    return _repository.getSuggestion(userId: userId, exerciseId: exerciseId);
  }
}
