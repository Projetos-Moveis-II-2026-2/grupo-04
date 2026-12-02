import 'package:flutter/material.dart';

/// Componente único de marca Olimpus.
///
/// Exibe o logotipo oficial (`assets/branding/olimpus_badge.png`) e o nome do app.
/// Utiliza [Wrap] para permitir adaptação fluida em caso de fontes ampliadas
/// (acessibilidade / TextScaler) ou telas estreitas, sem gerar overflow.
class OlimpusBrand extends StatelessWidget {
  const OlimpusBrand({super.key, this.compact = false});

  /// Se verdadeiro, renderiza uma versão mais compacta.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final logoSize = compact ? 28.0 : 36.0;

    return Semantics(
      label: 'Logotipo Olimpus',
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8.0,
        runSpacing: 4.0,
        children: [
          ClipOval(
            child: Image.asset(
              'assets/branding/olimpus_badge.png',
              width: logoSize,
              height: logoSize,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                width: logoSize,
                height: logoSize,
                padding: EdgeInsets.all(compact ? 4 : 6),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.fitness_center_rounded,
                  size: compact ? 16 : 20,
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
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
