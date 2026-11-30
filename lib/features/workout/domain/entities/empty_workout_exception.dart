import 'package:olimpus/core/errors/app_exception.dart';

/// Lançada ao tentar concluir um treino que não possui nenhuma série concluída.
final class EmptyWorkoutException extends AppException {
  const EmptyWorkoutException([
    super.message =
        'Não é possível concluir um treino sem ao menos uma série concluída.',
  ]);
}
