import 'package:flutter/material.dart';

/// Componente único de marca Olimpus.
///
/// Exibe o ícone provisório e o nome do app.
/// Utiliza [Wrap] para permitir adaptação fluida em caso de fontes ampliadas
/// (acessibilidade / TextScaler) ou telas estreitas, sem gerar overflow.
/// Este componente foi desenhado para ser trocado em um só lugar
/// quando o logo definitivo da issue #130 for integrado.
class OlimpusBrand extends StatelessWidget {
  const OlimpusBrand({super.key, this.compact = false});

  /// Se verdadeiro, renderiza uma versão mais compacta.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Semantics(
      label: 'Logotipo Olimpus',
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8.0,
        runSpacing: 4.0,
        children: [
          Container(
            padding: EdgeInsets.all(compact ? 4 : 6),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: colorScheme.primary.withValues(alpha: 0.15),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(
              Icons.fitness_center_rounded,
              size: compact ? 16 : 20,
              color: colorScheme.onPrimaryContainer,
            ),
          ),
          Text(
            'Olimpus',
            style:
                (compact
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.titleLarge)
                    ?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                      color: colorScheme.primary,
                    ),
          ),
        ],
      ),
    );
  }
}
