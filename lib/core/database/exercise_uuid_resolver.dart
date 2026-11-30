import 'package:drift/drift.dart';
import 'package:olimpus/core/database/app_database.dart';
import 'package:olimpus/core/utils/uuid_v4.dart';
import 'package:olimpus/features/workout/data/datasources/exercise_catalog_remote_datasource.dart';

/// Resolve um identificador local de exercício (UUID, slug ou `external_id`)
/// para o UUID canônico da tabela `exercise_library` no Supabase.
///
/// Reutilizável pela sincronização de séries/fichas, pela sugestão de carga
/// por IA e pela substituição de exercícios.
abstract interface class IExerciseUuidResolver {
  /// Tenta resolver [idOrExternalId] para o UUID remoto do exercício.
  ///
  /// Ordem de busca:
  /// 1. Se [idOrExternalId] já é um UUID válido, retorna imediatamente.
  /// 2. Procura localmente em `exercise_library` (`id`, `external_id` ou
  ///    `remote_id`) e devolve `remoteId` ou `id` caso seja UUID válido.
  /// 3. Quando [allowRemote] é `true`, consulta a fonte remota
  ///    (`IExerciseCatalogRemoteDataSource.resolveExerciseUuid`). Se o remoto
  ///    devolver um UUID válido e existir registro local, atualiza apenas
  ///    `remoteId` localmente (preservando o `id` local).
  ///
  /// Retorna `null` se não for possível resolver. Erros de rede na etapa remota
  /// propagam para o chamador decidir entre retentar ou exibir aviso offline.
  Future<String?> resolve(String idOrExternalId, {bool allowRemote = true});
}

class ExerciseUuidResolver implements IExerciseUuidResolver {
  ExerciseUuidResolver(this._db, {this._remoteDataSource});

  final AppDatabase _db;
  final IExerciseCatalogRemoteDataSource? _remoteDataSource;

  @override
  Future<String?> resolve(
    String idOrExternalId, {
    bool allowRemote = true,
  }) async {
    final trimmed = idOrExternalId.trim();
    if (trimmed.isEmpty) return null;
    if (UuidV4.isValid(trimmed)) return trimmed;

    final row =
        await (_db.select(_db.exerciseLibraryTable)
              ..where(
                (e) =>
                    e.id.equals(trimmed) |
                    e.externalId.equals(trimmed) |
                    e.remoteId.equals(trimmed),
              )
              ..limit(1))
            .getSingleOrNull();

    if (row != null) {
      final remoteId = row.remoteId;
      if (remoteId != null && UuidV4.isValid(remoteId)) {
        return remoteId;
      }
      if (UuidV4.isValid(row.id)) {
        return row.id;
      }
    }

    if (!allowRemote || _remoteDataSource == null) {
      return null;
    }

    final lookupKey = row?.externalId ?? trimmed;
    final resolved = await _remoteDataSource.resolveExerciseUuid(lookupKey);
    if (resolved == null || !UuidV4.isValid(resolved)) {
      return null;
    }

    if (row != null && row.remoteId != resolved) {
      await (_db.update(_db.exerciseLibraryTable)
            ..where((e) => e.id.equals(row.id)))
          .write(ExerciseLibraryTableCompanion(remoteId: Value(resolved)));
    }

    return resolved;
  }
}
