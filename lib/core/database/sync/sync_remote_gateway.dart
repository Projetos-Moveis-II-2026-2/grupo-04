import 'package:olimpus/core/database/exercise_uuid_resolver.dart';
import 'package:olimpus/core/utils/uuid_v4.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Lançada quando um item na fila de sync referencia um `exercise_id` em slug
/// cujo UUID remoto ainda não pôde ser resolvido. Como implementa [Exception],
/// o [SyncQueueService] mantém o item na fila para retentativa posterior.
class UnresolvedExerciseUuidException implements Exception {
  const UnresolvedExerciseUuidException(this.exerciseId);

  final String exerciseId;

  @override
  String toString() =>
      'Não foi possível resolver o UUID remoto do exercício "$exerciseId".';
}

/// Porta mínima usada pelo SyncQueueService para falar com o Supabase.
/// Permite mock limpo nos testes (sem depender de Supabase.initialize).
abstract interface class SyncRemoteGateway {
  /// Faz upsert do payload em [table], conflitando por `id`.
  Future<void> upsert(String table, Map<String, dynamic> payload);

  /// Deleta o registro `id` em [table].
  Future<void> delete(String table, String id);

  /// Marca o registro local [localId] de [table] como sincronizado.
  Future<void> markSynced(String table, String localId);
}

/// Implementação real sobre o client do supabase_flutter.
class SupabaseSyncGateway implements SyncRemoteGateway {
  SupabaseSyncGateway(this._client, {this._exerciseUuidResolver});

  static const _tablesWithExerciseId = {'exercise_sets', 'template_exercises'};

  final SupabaseClient _client;
  final IExerciseUuidResolver? _exerciseUuidResolver;

  @override
  Future<void> upsert(String table, Map<String, dynamic> payload) async {
    final prepared = await _preparePayload(table, payload);
    await _client.from(table).upsert(prepared, onConflict: 'id');
  }

  Future<Map<String, dynamic>> _preparePayload(
    String table,
    Map<String, dynamic> payload,
  ) async {
    if (!_tablesWithExerciseId.contains(table)) return payload;

    final rawId = payload['exercise_id'];
    if (rawId is! String || rawId.isEmpty || UuidV4.isValid(rawId)) {
      return payload;
    }

    final resolver = _exerciseUuidResolver;
    if (resolver == null) {
      throw UnresolvedExerciseUuidException(rawId);
    }

    final resolved = await resolver.resolve(rawId, allowRemote: true);
    if (resolved == null || !UuidV4.isValid(resolved)) {
      throw UnresolvedExerciseUuidException(rawId);
    }

    return <String, dynamic>{...payload, 'exercise_id': resolved};
  }

  @override
  Future<void> delete(String table, String id) =>
      _client.from(table).delete().eq('id', id);

  @override
  Future<void> markSynced(String table, String localId) async {
    // Marcação é sempre local; nada a fazer no remoto.
  }
}
