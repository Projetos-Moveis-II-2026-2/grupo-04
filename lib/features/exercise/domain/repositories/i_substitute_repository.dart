import 'package:olimpus/features/exercise/data/datasources/substitute_datasource.dart';

abstract interface class ISubstituteRepository {
  /// Busca substituições do catálogo de exercícios via RPC `find_substitutes`.
  Future<List<SubstituteSuggestion>> getCatalogSubstitutes(String exerciseId);

  /// Busca sugestões de substitutos da IA via Edge Function `suggest-substitute`
  /// com cache local de 7 dias e tratamento de rate-limit (429).
  Future<List<SubstituteSuggestion>> getAiSubstitutes({
    required String exerciseId,
    String? userId,
  });

  /// Busca substitutos do catálogo; se vazio, cai no fallback automático da IA.
  Future<List<SubstituteSuggestion>> getSubstitutes({
    required String exerciseId,
    String? userId,
  });

  /// Retorna as sugestões da IA salvas em cache para o exercício se ainda válidas (7 dias).
  List<SubstituteSuggestion>? getCachedAiSubstitutes({
    required String exerciseId,
    String? userId,
  });

  /// Mapeia um identificador de exercício (UUID ou slug) para as informações
  /// completas do catálogo local (nome pt-BR, imagem, músculos, equipamento),
  /// sincronizando o catálogo remoto se ainda faltar.
  Future<SubstituteSuggestion?> resolveCatalogExercise(
    String idOrExternalId, {
    String? fallbackName,
    String? fallbackImageUrl,
    String? fallbackEquipment,
  });
}
