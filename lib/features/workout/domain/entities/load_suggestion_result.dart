import 'package:equatable/equatable.dart';

/// Sugestão de carga devolvida pela Edge Function `suggest-load`.
class LoadSuggestion extends Equatable {
  const LoadSuggestion({
    required this.suggestIncrease,
    required this.recommendation,
    required this.nextWeightKg,
    required this.nextReps,
  });

  factory LoadSuggestion.fromJson(Map<String, dynamic> json) {
    return LoadSuggestion(
      suggestIncrease: json['suggest_increase'] as bool? ?? false,
      recommendation: json['recommendation'] as String? ?? '',
      nextWeightKg: (json['next_weight_kg'] as num?)?.toDouble(),
      nextReps: (json['next_reps'] as num?)?.toInt(),
    );
  }

  final bool suggestIncrease;
  final String recommendation;
  final double? nextWeightKg;
  final int? nextReps;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'suggest_increase': suggestIncrease,
    'recommendation': recommendation,
    'next_weight_kg': nextWeightKg,
    'next_reps': nextReps,
  };

  @override
  List<Object?> get props => [
    suggestIncrease,
    recommendation,
    nextWeightKg,
    nextReps,
  ];
}

/// Resultado de domínio da sugestão de carga com metadados de cache/limite.
class LoadSuggestionResult extends Equatable {
  const LoadSuggestionResult({
    required this.suggestion,
    required this.fetchedAt,
    required this.nextAvailableAt,
    this.fromCache = false,
  });

  final LoadSuggestion suggestion;
  final DateTime fetchedAt;
  final DateTime nextAvailableAt;
  final bool fromCache;

  @override
  List<Object?> get props => [
    suggestion,
    fetchedAt,
    nextAvailableAt,
    fromCache,
  ];
}

/// Categorias de falha apresentáveis na UI (sem vazar texto bruto de exceção).
enum LoadSuggestionErrorKind { noHistory, offline, rateLimited, unavailable }

/// Exceção de domínio produzida ao solicitar sugestão de carga.
class LoadSuggestionException implements Exception {
  const LoadSuggestionException(this.kind, {this.nextAvailableAt});

  final LoadSuggestionErrorKind kind;
  final DateTime? nextAvailableAt;

  @override
  String toString() =>
      'LoadSuggestionException(kind: $kind, nextAvailableAt: $nextAvailableAt)';
}
