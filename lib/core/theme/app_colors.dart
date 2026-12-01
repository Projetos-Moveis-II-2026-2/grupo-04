import 'package:flutter/material.dart';

/// Paletas de cor disponíveis para o tema do aplicativo.
enum AppColorPalette {
  green(label: 'Verde', seed: Color(0xFF2E7D32)),
  blue(label: 'Azul', seed: Color(0xFF1565C0)),
  purple(label: 'Roxo', seed: Color(0xFF6A1B9A));

  const AppColorPalette({required this.label, required this.seed});

  /// Nome exibido para o usuário na tela de configurações.
  final String label;

  /// Cor semente utilizada na geração do [ColorScheme] Material 3.
  final Color seed;
}

/// Sementes de cor e tokens de superfície claro/preto do app.
abstract final class AppColors {
  static const Color seed = Color(0xFF2E7D32);

  // Tokens de superfície para Fundo Claro
  static const Color lightBackground = Color(0xFFF7FAF7);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceContainer = Color(0xFFF0F4F0);

  // Tokens de superfície para Fundo Preto (combinando com o logo preto da #130)
  static const Color darkBackground = Color(0xFF000000);
  static const Color darkCard = Color(0xFF0D0D10);
  static const Color darkSurfaceContainerHigh = Color(0xFF16161B);
  static const Color darkDivider = Color(0xFF222229);
}
