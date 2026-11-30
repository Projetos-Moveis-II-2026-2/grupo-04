import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Exibe a ilustração de autenticação de forma responsiva.
///
/// Reduz o tamanho em telas pequenas e se oculta quando o teclado
/// virtual estiver aberto, evitando estouro de layout (RenderFlex overflow).
/// Caso o asset não exista ou falhe ao carregar, exibe um ícone sutil de fallback.
class AuthIllustration extends StatelessWidget {
  const AuthIllustration({
    super.key,
    required this.assetPath,
    this.fallbackIcon = Icons.fitness_center_rounded,
    this.semanticLabel,
  });

  /// Caminho do arquivo SVG local em `assets/illustrations/`.
  final String assetPath;

  /// Ícone exibido como fallback caso o carregamento falhe.
  final IconData fallbackIcon;

  /// Descrição semântica para acessibilidade.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final isKeyboardOpen = mediaQuery.viewInsets.bottom > 0;
    final screenHeight = mediaQuery.size.height;

    // Se o teclado estiver aberto, oculta para priorizar campos e botões
    if (isKeyboardOpen) {
      return const SizedBox.shrink();
    }

    // Altura proporcional e segura para caber sem overflow em telas compactas (ex: 800x600 ou mobile)
    final double illustrationHeight = screenHeight <= 650 ? 75.0 : 130.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Center(
        child: SizedBox(
          height: illustrationHeight,
          child: SvgPicture.asset(
            assetPath,
            fit: BoxFit.contain,
            semanticsLabel: semanticLabel,
            placeholderBuilder: (_) =>
                _buildFallback(context, illustrationHeight),
            errorBuilder: (_, _, _) =>
                _buildFallback(context, illustrationHeight),
          ),
        ),
      ),
    );
  }

  Widget _buildFallback(BuildContext context, double height) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: height,
      width: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        shape: BoxShape.circle,
      ),
      child: Icon(
        fallbackIcon,
        size: height * 0.45,
        color: colorScheme.primary.withValues(alpha: 0.6),
      ),
    );
  }
}
