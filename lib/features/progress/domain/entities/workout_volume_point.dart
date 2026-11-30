import 'package:equatable/equatable.dart';

/// Ponto da série temporal de volume total por sessão concluída de uma ficha.
class WorkoutVolumePoint extends Equatable {
  const WorkoutVolumePoint({
    required this.sessionId,
    required this.date,
    required this.volumeKg,
  });

  final String sessionId;
  final DateTime date;
  final double volumeKg;

  @override
  List<Object?> get props => [sessionId, date, volumeKg];
}
