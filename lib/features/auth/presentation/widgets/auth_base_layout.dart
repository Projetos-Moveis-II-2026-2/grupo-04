import 'package:flutter/material.dart';

import 'auth_illustration.dart';
import 'olimpus_brand.dart';

/// Layout base compartilhado para todas as telas de autenticação.
///
/// Padroniza:
/// - Barra superior (AppBar) com título e cores do tema;
/// - Componente de marca unificado (`OlimpusBrand`);
/// - Ilustração vetorial responsiva (`AuthIllustration`);
/// - Texto de apoio / subtítulo opcional;
/// - Conteúdo principal (formulário ou mensagem);
/// - Ações secundárias (links de navegação);
/// - Tratamento responsivo contra overflow com teclado aberto e tela pequena.
class AuthBaseLayout extends StatelessWidget {
  const AuthBaseLayout({
    super.key,
    required this.title,
    this.appBar,
    this.illustrationPath,
    this.illustrationFallbackIcon = Icons.fitness_center_rounded,
    this.subtitle,
    this.sessionExpiredBanner,
    required this.child,
    this.secondaryActions,
    this.showBrand = true,
  });

  /// Título exibido na AppBar.
  final String title;

  /// AppBar customizada opcional.
  final PreferredSizeWidget? appBar;

  /// Caminho do arquivo SVG da ilustração (em `assets/illustrations/`).
  final String? illustrationPath;

  /// Ícone de fallback da ilustração caso o asset falhe.
  final IconData illustrationFallbackIcon;

  /// Texto de apoio exibido abaixo da ilustração/marca.
  final String? subtitle;

  /// Aviso de sessão expirada ou outro alerta de topo.
  final Widget? sessionExpiredBanner;

  /// Formulário ou conteúdo central da tela.
  final Widget child;

  /// Lista de botões/links secundários exibidos no rodapé do conteúdo.
  final List<Widget>? secondaryActions;

  /// Define se o componente de marca deve ser exibido.
  final bool showBrand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final mediaQuery = MediaQuery.of(context);
    final isKeyboardOpen = mediaQuery.viewInsets.bottom > 0;

    return Scaffold(
      appBar: appBar ?? AppBar(title: Text(title), centerTitle: true),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.symmetric(
              horizontal: 24.0,
              vertical: 8.0,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (sessionExpiredBanner != null) ...[
                    sessionExpiredBanner!,
                    const SizedBox(height: 12),
                  ],
                  if (showBrand) ...[
                    OlimpusBrand(compact: isKeyboardOpen),
                    const SizedBox(height: 4),
                  ],
                  if (illustrationPath != null)
                    AuthIllustration(
                      assetPath: illustrationPath!,
                      fallbackIcon: illustrationFallbackIcon,
                    ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8.0),
                      child: Text(
                        subtitle!,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  child,
                  if (secondaryActions != null &&
                      secondaryActions!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    ...secondaryActions!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
