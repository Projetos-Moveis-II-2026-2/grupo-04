import 'dart:async' as dart_async;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:olimpus/core/ai/ai_response_cache.dart';
import 'package:olimpus/core/database/exercise_uuid_resolver.dart';
import 'package:olimpus/core/errors/app_exception.dart';
import 'package:olimpus/features/workout/data/datasources/ai_datasource.dart';
import 'package:olimpus/features/workout/domain/entities/load_suggestion_result.dart';
import 'package:olimpus/features/workout/domain/repositories/i_load_suggestion_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class LoadSuggestionRepositoryImpl implements ILoadSuggestionRepository {
  LoadSuggestionRepositoryImpl({
    required this._aiDatasource,
    required this._uuidResolver,
    required this._cache,
    required this._flushSyncQueue,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const String cacheNamespace = 'load_suggestion';

  final AiDatasource _aiDatasource;
  final IExerciseUuidResolver _uuidResolver;
  final IAiResponseCache _cache;
  final Future<void> Function() _flushSyncQueue;
  final DateTime Function() _now;

  @override
  Future<LoadSuggestionResult> getSuggestion({
    required String userId,
    required String exerciseId,
  }) async {
    final now = _now().toUtc();

    // 1. Resolução local (sem rede) para consultar cache de 7 dias imediatamente.
    final localUuid = await _uuidResolver.resolve(
      exerciseId,
      allowRemote: false,
    );
    final localHit = _findCached(
      userId: userId,
      keys: [?localUuid, exerciseId],
    );
    if (localHit != null && localHit.isFreshAt(now)) {
      return _toResult(localHit, fromCache: true);
    }

    // 2. Drena a SyncQueue para enviar séries pendentes antes de consultar a IA.
    //    Falhas no flush nunca devem quebrar a tela.
    try {
      await _flushSyncQueue();
    } on Object {
      // Ignorado propositalmente; o auto-processor retenta depois.
    }

    // 3. Resolve UUID (banco local + fallback remoto quando necessário).
    final String? resolvedUuid;
    try {
      resolvedUuid =
          localUuid ??
          await _uuidResolver.resolve(exerciseId, allowRemote: true);
    } on Object catch (error) {
      throw _mapError(error);
    }

    if (resolvedUuid == null) {
      throw const LoadSuggestionException(LoadSuggestionErrorKind.unavailable);
    }

    // Caso o UUID só tenha sido descoberto agora via remoto, revalida o cache.
    if (resolvedUuid != localUuid && resolvedUuid != exerciseId) {
      final remoteKeyHit = _findCached(userId: userId, keys: [resolvedUuid]);
      if (remoteKeyHit != null && remoteKeyHit.isFreshAt(now)) {
        return _toResult(remoteKeyHit, fromCache: true);
      }
    }

    // 4. Chama a Edge Function `suggest-load`.
    try {
      final suggestion = await _aiDatasource.getSuggestion(resolvedUuid);
      final fetchedAt = _now().toUtc();
      final nextAvailableAt = fetchedAt.add(
        SharedPreferencesAiResponseCache.defaultTtl,
      );

      await _writeCache(
        userId: userId,
        rawExerciseId: exerciseId,
        resolvedUuid: resolvedUuid,
        data: suggestion.toJson(),
        fetchedAt: fetchedAt,
        nextAvailableAt: nextAvailableAt,
      );

      return LoadSuggestionResult(
        suggestion: suggestion,
        fetchedAt: fetchedAt,
        nextAvailableAt: nextAvailableAt,
        fromCache: false,
      );
    } on SuggestionRateLimited catch (error) {
      debugPrint('[IA] suggest-load falhou: $error');
      final saved = _findCached(
        userId: userId,
        keys: [resolvedUuid, exerciseId],
      );
      if (saved != null) {
        final effectiveNext =
            error.nextAvailableAt?.toUtc() ?? saved.nextAvailableAt;
        if (error.nextAvailableAt != null) {
          await _writeCache(
            userId: userId,
            rawExerciseId: exerciseId,
            resolvedUuid: resolvedUuid,
            data: saved.data,
            fetchedAt: saved.fetchedAt,
            nextAvailableAt: effectiveNext,
          );
        }
        return LoadSuggestionResult(
          suggestion: LoadSuggestion.fromJson(saved.data),
          fetchedAt: saved.fetchedAt,
          nextAvailableAt: effectiveNext,
          fromCache: true,
        );
      }
      throw LoadSuggestionException(
        LoadSuggestionErrorKind.rateLimited,
        nextAvailableAt: error.nextAvailableAt,
      );
    } on Object catch (error) {
      throw _mapError(error);
    }
  }

  CachedAiResponse? _findCached({
    required String userId,
    required List<String> keys,
  }) {
    final seen = <String>{};
    for (final key in keys) {
      if (key.isEmpty || !seen.add(key)) continue;
      final hit = _cache.read(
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
    await _cache.write(
      namespace: cacheNamespace,
      userId: userId,
      exerciseId: resolvedUuid,
      data: data,
      fetchedAt: fetchedAt,
      nextAvailableAt: nextAvailableAt,
    );
    if (rawExerciseId.isNotEmpty && rawExerciseId != resolvedUuid) {
      await _cache.write(
        namespace: cacheNamespace,
        userId: userId,
        exerciseId: rawExerciseId,
        data: data,
        fetchedAt: fetchedAt,
        nextAvailableAt: nextAvailableAt,
      );
    }
  }

  LoadSuggestionResult _toResult(
    CachedAiResponse cached, {
    required bool fromCache,
  }) {
    return LoadSuggestionResult(
      suggestion: LoadSuggestion.fromJson(cached.data),
      fetchedAt: cached.fetchedAt,
      nextAvailableAt: cached.nextAvailableAt,
      fromCache: fromCache,
    );
  }

  LoadSuggestionException _mapError(Object error) {
    if (error is LoadSuggestionException) return error;

    debugPrint('[IA] suggest-load falhou: $error');

    if (error is FunctionException) {
      if (error.status == 404) {
        return const LoadSuggestionException(LoadSuggestionErrorKind.noHistory);
      }
      if (error.status == 429) {
        final payload = error.details;
        final nextAt = payload is Map && payload['next_available_at'] is String
            ? DateTime.tryParse(payload['next_available_at'] as String)
            : null;
        return LoadSuggestionException(
          LoadSuggestionErrorKind.rateLimited,
          nextAvailableAt: nextAt,
        );
      }
      return const LoadSuggestionException(LoadSuggestionErrorKind.unavailable);
    }

    if (_isNetworkError(error)) {
      return const LoadSuggestionException(LoadSuggestionErrorKind.offline);
    }

    return const LoadSuggestionException(LoadSuggestionErrorKind.unavailable);
  }

  static bool _isNetworkError(Object error) {
    if (error is SocketException ||
        error is dart_async.TimeoutException ||
        error is NetworkException ||
        error is TimeoutException ||
        error is AuthRetryableFetchException) {
      return true;
    }

    final typeName = error.runtimeType.toString().toLowerCase();
    if (typeName.contains('clientexception') ||
        typeName.contains('socketexception')) {
      return true;
    }

    final text = error.toString().toLowerCase();
    return text.contains('socketexception') ||
        text.contains('failed host lookup') ||
        text.contains('network is unreachable') ||
        text.contains('connection refused') ||
        text.contains('connection reset') ||
        text.contains('connection closed') ||
        text.contains('xmlhttprequest');
  }
}
