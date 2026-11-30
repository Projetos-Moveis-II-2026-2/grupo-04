import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:olimpus/core/ai/ai_response_cache.dart';
import 'package:olimpus/core/database/app_database.dart';
import 'package:olimpus/core/database/exercise_uuid_resolver.dart';
import 'package:olimpus/core/utils/uuid_v4.dart';
import 'package:olimpus/features/exercise/data/datasources/exercise_local_datasource.dart';
import 'package:olimpus/features/exercise/data/datasources/substitute_datasource.dart';
import 'package:olimpus/features/exercise/domain/repositories/i_substitute_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SubstituteRepositoryImpl implements ISubstituteRepository {
  SubstituteRepositoryImpl({
    required this.datasource,
    required this.localDataSource,
    required this.db,
    required this.uuidResolver,
    required this.cache,
    this.defaultUserId = 'local-user',
    this.ensureCatalogSynced,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const String cacheNamespace = 'exercise_substitute';

  final SubstituteDatasource datasource;
  final ExerciseLocalDataSource localDataSource;
  final AppDatabase db;
  final IExerciseUuidResolver uuidResolver;
  final IAiResponseCache cache;
  final String defaultUserId;
  final Future<void> Function()? ensureCatalogSynced;
  final DateTime Function() _now;

  @override
  Future<List<SubstituteSuggestion>> getCatalogSubstitutes(
    String exerciseId,
  ) async {
    String? resolvedUuid;
    try {
      resolvedUuid = await uuidResolver.resolve(exerciseId, allowRemote: true);
    } on Object {
      resolvedUuid = null;
    }
    final targetId = resolvedUuid ?? exerciseId;

    try {
      final suggestions = await datasource.getCatalogSubstitutes(targetId);
      final localized = await _localizeSuggestions(suggestions);
      return localized;
    } on Object catch (error) {
      if (SubstituteDatasource.isNetworkError(error)) {
        throw const SubstituteException(SubstituteErrorKind.offline);
      }
      if (error is SubstituteException) rethrow;
      throw const SubstituteException(SubstituteErrorKind.unavailable);
    }
  }

  @override
  List<SubstituteSuggestion>? getCachedAiSubstitutes({
    required String exerciseId,
    String? userId,
  }) {
    final effectiveUserId = userId ?? defaultUserId;
    final now = _now().toUtc();
    final hit = _findCached(userId: effectiveUserId, keys: [exerciseId]);
    if (hit != null && hit.isFreshAt(now)) {
      final suggestions = _decodeSuggestions(hit.data);
      if (suggestions.isNotEmpty) {
        return suggestions;
      }
    }
    return null;
  }

  @override
  Future<List<SubstituteSuggestion>> getAiSubstitutes({
    required String exerciseId,
    String? userId,
  }) async {
    final effectiveUserId = userId ?? defaultUserId;
    final now = _now().toUtc();

    // 1. Tenta resolver UUID apenas localmente para verificar cache de 7 dias sem bater na rede
    final localUuid = await uuidResolver.resolve(
      exerciseId,
      allowRemote: false,
    );
    final localHit = _findCached(
      userId: effectiveUserId,
      keys: [?localUuid, exerciseId],
    );
    if (localHit != null && localHit.isFreshAt(now)) {
      final suggestions = _decodeSuggestions(localHit.data);
      if (suggestions.isNotEmpty) {
        final localized = await _localizeSuggestions(suggestions);
        return localized;
      }
    }

    // 2. Resolve UUID canônico com fallback remoto se necessário
    final String? resolvedUuid;
    try {
      resolvedUuid =
          localUuid ??
          await uuidResolver.resolve(exerciseId, allowRemote: true);
    } on Object catch (error) {
      throw _mapError(error);
    }

    if (resolvedUuid == null) {
      throw const SubstituteException(SubstituteErrorKind.unavailable);
    }

    // Se o UUID remoto foi resolvido agora, recheca o cache
    if (resolvedUuid != localUuid && resolvedUuid != exerciseId) {
      final remoteHit = _findCached(
        userId: effectiveUserId,
        keys: [resolvedUuid],
      );
      if (remoteHit != null && remoteHit.isFreshAt(now)) {
        final suggestions = _decodeSuggestions(remoteHit.data);
        if (suggestions.isNotEmpty) {
          final localized = await _localizeSuggestions(suggestions);
          return localized;
        }
      }
    }

    // 3. Invoca a Edge Function suggest-substitute
    try {
      final suggestions = await datasource.getAiSubstitutes(resolvedUuid);
      final fetchedAt = _now().toUtc();
      final nextAvailableAt = fetchedAt.add(
        SharedPreferencesAiResponseCache.defaultTtl,
      );

      // Não grava resposta vazia no cache
      if (suggestions.isNotEmpty) {
        final payload = {
          'substitutes': suggestions.map((s) => s.toJson()).toList(),
        };

        await _writeCache(
          userId: effectiveUserId,
          rawExerciseId: exerciseId,
          resolvedUuid: resolvedUuid,
          data: payload,
          fetchedAt: fetchedAt,
          nextAvailableAt: nextAvailableAt,
        );
      }

      final localized = await _localizeSuggestions(suggestions);
      return localized;
    } on SubstituteRateLimited catch (error) {
      debugPrint('[IA] suggest-substitute falhou: $error');
      // Requisito 2: em 429 mostrar a salva se houver, senão mensagem de limite com a data
      final saved = _findCached(
        userId: effectiveUserId,
        keys: [resolvedUuid, exerciseId],
      );
      if (saved != null) {
        final suggestions = _decodeSuggestions(saved.data);
        if (suggestions.isNotEmpty) {
          final localized = await _localizeSuggestions(suggestions);
          return localized;
        }
      }
      throw SubstituteException(
        SubstituteErrorKind.rateLimited,
        nextAvailableAt: error.nextAvailableAt,
      );
    } on Object catch (error) {
      debugPrint('[IA] suggest-substitute falhou: $error');
      throw _mapError(error);
    }
  }

  @override
  Future<List<SubstituteSuggestion>> getSubstitutes({
    required String exerciseId,
    String? userId,
  }) async {
    final catalog = await getCatalogSubstitutes(exerciseId);
    if (catalog.isNotEmpty) {
      return catalog;
    }

    // Fallback automático para a IA quando o catálogo vem vazio
    return getAiSubstitutes(exerciseId: exerciseId, userId: userId);
  }

  @override
  Future<SubstituteSuggestion?> resolveCatalogExercise(
    String idOrExternalId, {
    String? fallbackName,
    String? fallbackImageUrl,
    String? fallbackEquipment,
  }) async {
    final trimmed = idOrExternalId.trim();
    if (trimmed.isEmpty) return null;

    ExerciseLibrary? row = await _findExerciseRow(trimmed);
    if (row == null && ensureCatalogSynced != null) {
      try {
        await ensureCatalogSynced!();
        row = await _findExerciseRow(trimmed);
      } on Object catch (e) {
        debugPrint('ensureCatalogSynced falhou: $e');
      }
    }

    if (row != null) {
      final effectiveId =
          (row.remoteId != null && UuidV4.isValid(row.remoteId!))
          ? row.remoteId!
          : (UuidV4.isValid(row.id)
                ? row.id
                : (UuidV4.isValid(trimmed) ? trimmed : row.id));

      final firstImage = row.imageUrls != null && row.imageUrls!.isNotEmpty
          ? row.imageUrls!.split(',').first.trim()
          : fallbackImageUrl;

      return SubstituteSuggestion(
        id: effectiveId,
        externalId: row.externalId,
        name: row.name,
        equipment: row.equipment ?? fallbackEquipment,
        imageUrl: firstImage,
      );
    }

    // Caso não encontre mesmo após sync, retorna com dados de fallback
    return SubstituteSuggestion(
      id: trimmed,
      externalId: null,
      name: fallbackName ?? trimmed,
      equipment: fallbackEquipment,
      imageUrl: fallbackImageUrl,
    );
  }

  Future<ExerciseLibrary?> _findExerciseRow(String key) {
    return (db.select(db.exerciseLibraryTable)..where(
          (e) =>
              e.id.equals(key) |
              e.remoteId.equals(key) |
              e.externalId.equals(key),
        ))
        .getSingleOrNull();
  }

  CachedAiResponse? _findCached({
    required String userId,
    required List<String> keys,
  }) {
    final seen = <String>{};
    for (final key in keys) {
      if (key.isEmpty || !seen.add(key)) continue;
      final hit = cache.read(
        namespace: cacheNamespace,
        userId: userId,
        exerciseId: key,
      );
      if (hit != null) return hit;
    }
    return null;
  }

  Future<void> _writeCache({
    required String userId,
    required String rawExerciseId,
    required String resolvedUuid,
    required Map<String, dynamic> data,
    required DateTime fetchedAt,
    required DateTime nextAvailableAt,
  }) async {
    await cache.write(
      namespace: cacheNamespace,
      userId: userId,
      exerciseId: resolvedUuid,
      data: data,
      fetchedAt: fetchedAt,
      nextAvailableAt: nextAvailableAt,
    );

    if (rawExerciseId.isNotEmpty && rawExerciseId != resolvedUuid) {
      await cache.write(
        namespace: cacheNamespace,
        userId: userId,
        exerciseId: rawExerciseId,
        data: data,
        fetchedAt: fetchedAt,
        nextAvailableAt: nextAvailableAt,
      );
    }
  }

  List<SubstituteSuggestion> _decodeSuggestions(Map<String, dynamic> data) {
    final list = data['substitutes'];
    if (list is! List) return const [];
    return list
        .map((item) {
          if (item is Map<String, dynamic>) {
            return SubstituteSuggestion.fromJson(item).copyWith(isAi: true);
          }
          if (item is Map) {
            return SubstituteSuggestion.fromJson(
              Map<String, dynamic>.from(item),
            ).copyWith(isAi: true);
          }
          return null;
        })
        .whereType<SubstituteSuggestion>()
        .where((s) => s.id.trim().isNotEmpty)
        .toList();
  }

  Future<List<SubstituteSuggestion>> _localizeSuggestions(
    List<SubstituteSuggestion> suggestions,
  ) async {
    if (suggestions.isEmpty) return suggestions;

    final keys = <String>[
      for (final s in suggestions) ...[
        if (s.id.isNotEmpty) s.id,
        if (s.externalId != null && s.externalId!.isNotEmpty) s.externalId!,
      ],
    ];
    if (keys.isEmpty) return suggestions;

    final localizedNames = await localDataSource.findNamesByKeys(keys);
    if (localizedNames.isEmpty) return suggestions;

    return suggestions
        .map((s) {
          final translated =
              localizedNames[s.id] ??
              (s.externalId != null ? localizedNames[s.externalId!] : null);
          return translated != null ? s.copyWith(name: translated) : s;
        })
        .toList(growable: false);
  }

  SubstituteException _mapError(Object error) {
    if (error is SubstituteException) return error;

    debugPrint('[IA] suggest-substitute falhou: $error');

    if (error is FunctionException) {
      if (error.status == 429) {
        final payload = error.details;
        final nextAt = payload is Map && payload['next_available_at'] is String
            ? DateTime.tryParse(payload['next_available_at'] as String)
            : null;
        return SubstituteException(
          SubstituteErrorKind.rateLimited,
          nextAvailableAt: nextAt,
        );
      }
      return const SubstituteException(SubstituteErrorKind.unavailable);
    }

    if (SubstituteDatasource.isNetworkError(error)) {
      return const SubstituteException(SubstituteErrorKind.offline);
    }

    return const SubstituteException(SubstituteErrorKind.unavailable);
  }
}
