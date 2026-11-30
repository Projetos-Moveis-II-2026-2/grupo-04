import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Registro salvo no cache local de respostas de IA.
class CachedAiResponse extends Equatable {
  const CachedAiResponse({
    required this.data,
    required this.fetchedAt,
    required this.nextAvailableAt,
  });

  final Map<String, dynamic> data;
  final DateTime fetchedAt;
  final DateTime nextAvailableAt;

  /// `true` enquanto [now] estiver antes de [nextAvailableAt] (dentro da janela
  /// de 7 dias do rate limit).
  bool isFreshAt(DateTime now) => now.toUtc().isBefore(nextAvailableAt.toUtc());

  Map<String, dynamic> toJson() => <String, dynamic>{
    'data': data,
    'fetched_at': fetchedAt.toUtc().toIso8601String(),
    'next_available_at': nextAvailableAt.toUtc().toIso8601String(),
  };

  static CachedAiResponse? tryFromJson(Map<String, dynamic> json) {
    final rawData = json['data'];
    final fetchedRaw = json['fetched_at'];
    final nextRaw = json['next_available_at'];
    if (rawData is! Map || fetchedRaw is! String) return null;

    final fetchedAt = DateTime.tryParse(fetchedRaw)?.toUtc();
    if (fetchedAt == null) return null;

    final nextAvailableAt =
        (nextRaw is String ? DateTime.tryParse(nextRaw)?.toUtc() : null) ??
        fetchedAt.add(SharedPreferencesAiResponseCache.defaultTtl);

    return CachedAiResponse(
      data: Map<String, dynamic>.from(rawData),
      fetchedAt: fetchedAt,
      nextAvailableAt: nextAvailableAt,
    );
  }

  @override
  List<Object?> get props => [data, fetchedAt, nextAvailableAt];
}

/// Cache local reutilizável para respostas de IA, chaveado por
/// `(namespace, userId, exerciseId)`.
///
/// Namespaces sugeridos:
/// - `'load_suggestion'` (sugestão de carga na tela de treino)
/// - `'exercise_substitute'` (substituição de exercícios)
abstract interface class IAiResponseCache {
  CachedAiResponse? read({
    required String namespace,
    required String userId,
    required String exerciseId,
  });

  Future<void> write({
    required String namespace,
    required String userId,
    required String exerciseId,
    required Map<String, dynamic> data,
    required DateTime fetchedAt,
    DateTime? nextAvailableAt,
  });

  Future<void> remove({
    required String namespace,
    required String userId,
    required String exerciseId,
  });
}

/// Implementação sobre `SharedPreferences`.
///
/// Chave: `ai_cache:<namespace>:<userId>:<exerciseId>`.
class SharedPreferencesAiResponseCache implements IAiResponseCache {
  SharedPreferencesAiResponseCache(this._prefs);

  static const Duration defaultTtl = Duration(days: 7);

  final SharedPreferences _prefs;

  static String buildKey({
    required String namespace,
    required String userId,
    required String exerciseId,
  }) => 'ai_cache:$namespace:$userId:$exerciseId';

  @override
  CachedAiResponse? read({
    required String namespace,
    required String userId,
    required String exerciseId,
  }) {
    final raw = _prefs.getString(
      buildKey(namespace: namespace, userId: userId, exerciseId: exerciseId),
    );
    if (raw == null || raw.isEmpty) return null;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return CachedAiResponse.tryFromJson(Map<String, dynamic>.from(decoded));
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write({
    required String namespace,
    required String userId,
    required String exerciseId,
    required Map<String, dynamic> data,
    required DateTime fetchedAt,
    DateTime? nextAvailableAt,
  }) {
    final utcFetchedAt = fetchedAt.toUtc();
    final entry = CachedAiResponse(
      data: data,
      fetchedAt: utcFetchedAt,
      nextAvailableAt: nextAvailableAt?.toUtc() ?? utcFetchedAt.add(defaultTtl),
    );
    return _prefs.setString(
      buildKey(namespace: namespace, userId: userId, exerciseId: exerciseId),
      jsonEncode(entry.toJson()),
    );
  }

  @override
  Future<void> remove({
    required String namespace,
    required String userId,
    required String exerciseId,
  }) {
    return _prefs.remove(
      buildKey(namespace: namespace, userId: userId, exerciseId: exerciseId),
    );
  }
}
