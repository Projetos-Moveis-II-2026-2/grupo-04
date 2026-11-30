import 'dart:async' as dart_async;
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

enum SubstituteErrorKind { rateLimited, offline, unavailable, noCatalogMatch }

class SubstituteException implements Exception {
  const SubstituteException(this.kind, {this.nextAvailableAt, this.message});

  final SubstituteErrorKind kind;
  final DateTime? nextAvailableAt;
  final String? message;

  String get userMessage {
    if (message != null && message!.isNotEmpty) return message!;
    switch (kind) {
      case SubstituteErrorKind.rateLimited:
        if (nextAvailableAt != null) {
          final local = nextAvailableAt!.toLocal();
          final day = local.day.toString().padLeft(2, '0');
          final month = local.month.toString().padLeft(2, '0');
          final hour = local.hour.toString().padLeft(2, '0');
          final minute = local.minute.toString().padLeft(2, '0');
          return 'Limite semanal atingido. Assistente disponível a partir de $day/$month às $hour:$minute.';
        }
        return 'Limite semanal de sugestões atingido. Tente novamente mais tarde.';
      case SubstituteErrorKind.offline:
        return 'Sem conexão com a internet. Verifique sua rede e tente novamente.';
      case SubstituteErrorKind.unavailable:
        return 'Assistente de IA temporariamente indisponível. Tente novamente mais tarde.';
      case SubstituteErrorKind.noCatalogMatch:
        return 'Nenhuma substituição encontrada para este exercício.';
    }
  }

  @override
  String toString() => userMessage;
}

class SubstituteRateLimited extends SubstituteException {
  SubstituteRateLimited(DateTime? nextAvailableAt)
    : super(
        SubstituteErrorKind.rateLimited,
        nextAvailableAt: nextAvailableAt,
        message: nextAvailableAt != null
            ? 'Assistente disponível a partir de $nextAvailableAt'
            : 'Assistente disponível em breve',
      );
}

/// Linha de substituição — vem da RPC `find_substitutes` (camada 1)
/// ou do fallback LLM `suggest-substitute` (camada 2).
class SubstituteSuggestion {
  const SubstituteSuggestion({
    required this.id,
    this.externalId,
    required this.name,
    required this.equipment,
    required this.imageUrl,
    this.reason,
    this.isAi = false,
  });

  factory SubstituteSuggestion.fromRpcRow(Map<String, dynamic> row) {
    return SubstituteSuggestion(
      id: row['id'] as String,
      externalId: row['external_id'] as String?,
      name: row['name'] as String,
      equipment: row['equipment'] as String?,
      imageUrl: row['image_url'] as String?,
      isAi: false,
    );
  }

  factory SubstituteSuggestion.fromLlmJson(Map<String, dynamic> json) {
    return SubstituteSuggestion(
      // fallback LLM sem match no catálogo: sem id selecionável
      id: json['matched_id'] as String? ?? '',
      externalId: json['matched_external_id'] as String?,
      name: json['matched_name'] as String? ?? json['name'] as String,
      equipment: json['equipment'] as String?,
      imageUrl: json['image_url'] as String?,
      reason: json['reason'] as String?,
      isAi: true,
    );
  }

  factory SubstituteSuggestion.fromJson(Map<String, dynamic> json) {
    final effectiveId =
        (json['id'] as String?)?.trim() ??
        (json['matched_id'] as String?)?.trim() ??
        '';
    return SubstituteSuggestion(
      id: effectiveId,
      externalId:
          (json['external_id'] as String?) ??
          (json['matched_external_id'] as String?),
      name:
          (json['name'] as String?) ?? (json['matched_name'] as String?) ?? '',
      equipment: json['equipment'] as String?,
      imageUrl: json['image_url'] as String?,
      reason: json['reason'] as String?,
      isAi: json['is_ai'] as bool? ?? false,
    );
  }

  final String id;
  final String? externalId;
  final String name;
  final String? equipment;
  final String? imageUrl;
  final String? reason;
  final bool isAi;

  bool get isSelectable => id.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
    'id': id,
    'external_id': externalId,
    'name': name,
    'equipment': equipment,
    'image_url': imageUrl,
    'reason': reason,
    'is_ai': isAi,
  };

  SubstituteSuggestion copyWith({
    String? id,
    String? externalId,
    String? name,
    String? equipment,
    String? imageUrl,
    String? reason,
    bool? isAi,
  }) {
    return SubstituteSuggestion(
      id: id ?? this.id,
      externalId: externalId ?? this.externalId,
      name: name ?? this.name,
      equipment: equipment ?? this.equipment,
      imageUrl: imageUrl ?? this.imageUrl,
      reason: reason ?? this.reason,
      isAi: isAi ?? this.isAi,
    );
  }
}

/// Camada 1: RPC `find_substitutes` (mesmos músculos, equipamento
/// diferente). Camada 2: Edge Function `suggest-substitute` via LLM,
/// com rate limit compartilhado.
class SubstituteDatasource {
  SubstituteDatasource(this._client);

  final SupabaseClient _client;

  /// Busca diretamente do catálogo estruturado via RPC.
  Future<List<SubstituteSuggestion>> getCatalogSubstitutes(
    String exerciseId,
  ) async {
    final rows = await _client.rpc(
      'find_substitutes',
      params: {'p_exercise_id': exerciseId, 'p_limit': 10},
    );

    return (rows as List)
        .cast<Map<String, dynamic>>()
        .map(SubstituteSuggestion.fromRpcRow)
        .toList();
  }

  /// Chama a Edge Function `suggest-substitute` diretamente via LLM.
  /// Descarta sugestões sem `matched_id` válido.
  Future<List<SubstituteSuggestion>> getAiSubstitutes(String exerciseId) async {
    try {
      final res = await _client.functions.invoke(
        'suggest-substitute',
        body: {'exercise_id': exerciseId},
      );
      final data = Map<String, dynamic>.from(res.data as Map);
      final rawList = ((data['substitutes'] as List?) ?? [])
          .cast<Map<String, dynamic>>();

      return rawList
          .where((json) {
            final matchedId = json['matched_id'];
            return matchedId is String && matchedId.trim().isNotEmpty;
          })
          .map(SubstituteSuggestion.fromLlmJson)
          .toList();
    } on FunctionException catch (e) {
      if (e.status == 429) {
        final payload = e.details;
        final nextAt = payload is Map && payload['next_available_at'] != null
            ? DateTime.tryParse(payload['next_available_at'] as String)
            : null;
        throw SubstituteRateLimited(nextAt);
      }
      rethrow;
    }
  }

  static bool isNetworkError(Object error) {
    if (error is SocketException ||
        error is dart_async.TimeoutException ||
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
