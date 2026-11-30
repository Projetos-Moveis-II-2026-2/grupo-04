import 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

export 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart'
    show LoadSuggestion;

/// Exceção de rate limit (1 chamada por exercício a cada 7 dias).
class SuggestionRateLimited implements Exception {
  SuggestionRateLimited(this.nextAvailableAt);

  final DateTime? nextAvailableAt;

  @override
  String toString() => 'Sugestão disponível a partir de $nextAvailableAt';
}

/// Invoca a Edge Function `suggest-load` (JWT do usuário anexado
/// automaticamente pela sessão atual).
class AiDatasource {
  AiDatasource(this._client);

  final SupabaseClient _client;

  Future<LoadSuggestion> getSuggestion(String exerciseId) async {
    try {
      final res = await _client.functions.invoke(
        'suggest-load',
        body: {'exercise_id': exerciseId},
      );
      return LoadSuggestion.fromJson(
        Map<String, dynamic>.from(res.data as Map),
      );
    } on FunctionException catch (e) {
      if (e.status == 429) {
        final payload = e.details;
        final nextAt = payload is Map && payload['next_available_at'] != null
            ? DateTime.tryParse(payload['next_available_at'] as String)
            : null;
        throw SuggestionRateLimited(nextAt);
      }
      rethrow;
    }
  }
}
