import 'package:equatable/equatable.dart';

/// Tipo de variação de carga em relação à sessão anterior.
enum WeightVariationType {
  /// Carga aumentou em relação à sessão anterior.
  up,

  /// Carga diminuiu em relação à sessão anterior.
  down,

  /// Carga permaneceu igual à sessão anterior.
  stable,

  /// Apenas uma sessão registrada (sem histórico comparativo).
  none,
}

/// Item de exercício na lista de progresso.
class ExerciseProgressItem extends Equatable {
  const ExerciseProgressItem({
    required this.exerciseId,
    required this.name,
    required this.primaryMuscles,
    required this.lastWeightKg,
    this.previousWeightKg,
    required this.variation,
    required this.lastSessionDate,
  });

  final String exerciseId;
  final String name;
  final List<String> primaryMuscles;
  final double lastWeightKg;
  final double? previousWeightKg;
  final WeightVariationType variation;
  final DateTime lastSessionDate;

  /// Diferença de peso em kg (última carga menos anterior, ou 0.0 caso não haja anterior).
  double get weightDiffKg =>
      previousWeightKg != null ? lastWeightKg - previousWeightKg! : 0.0;

  @override
  List<Object?> get props => [
    exerciseId,
    name,
    primaryMuscles,
    lastWeightKg,
    previousWeightKg,
    variation,
    lastSessionDate,
  ];
}
