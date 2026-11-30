import 'package:equatable/equatable.dart';

/// Resumo de uma ficha de treino que possui sessões concluídas pelo usuário.
class WorkoutProgressTemplate extends Equatable {
  const WorkoutProgressTemplate({
    required this.id,
    required this.name,
    required this.lastSessionDate,
  });

  final String id;
  final String name;
  final DateTime lastSessionDate;

  @override
  List<Object?> get props => [id, name, lastSessionDate];
}
