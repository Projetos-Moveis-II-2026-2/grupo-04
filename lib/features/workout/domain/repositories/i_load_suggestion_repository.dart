import 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart';

/// Contrato de domínio para obter a sugestão de carga por IA de um exercício.
abstract interface class ILoadSuggestionRepository {
  /// Obtém a sugestão de carga para [exerciseId] do usuário [userId].
  ///
  /// - Se houver resposta salva no aparelho dentro da janela de 7 dias, retorna
  ///   a salva sem chamar a Edge Function.
  /// - Caso contrário, drena a SyncQueue (ignorando falhas de flush), resolve
  ///   [exerciseId] para UUID remoto e chama a IA.
  /// - Em 429, devolve a última resposta salva se existir; senão lança
  ///   [LoadSuggestionException] com [LoadSuggestionErrorKind.rateLimited].
  Future<LoadSuggestionResult> getSuggestion({
    required String userId,
    required String exerciseId,
  });
}
