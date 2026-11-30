import 'package:flutter/material.dart';

/// Tela de Créditos e Atribuições do aplicativo Olimpus.
class CreditsPage extends StatelessWidget {
  const CreditsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Créditos')),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          Card(
            elevation: 0,
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.palette_outlined, color: colorScheme.primary),
                      const SizedBox(width: 12),
                      Text(
                        'Ilustrações',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'As ilustrações utilizadas no fluxo de autenticação foram '
                    'obtidas da plataforma Storyset (Freepik Company).',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Estilo: Pana. Cor principal personalizada: #2E7D32.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildCreditItem(
                    context,
                    title: 'Storyset',
                    author: 'Freepik Company',
                    url: 'https://storyset.com',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            elevation: 0,
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.verified_outlined, color: colorScheme.primary),
                      const SizedBox(width: 12),
                      Text(
                        'Ilustrações Utilizadas',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _buildAssetItem(
                    context,
                    'Login',
                    'auth_login.svg',
                    'Login illustration by Storyset',
                    'https://storyset.com/illustration/login/pana',
                  ),
                  _buildAssetItem(
                    context,
                    'Cadastro',
                    'auth_register.svg',
                    'Sign up illustration by Storyset',
                    'https://storyset.com/illustration/sign-up/pana',
                  ),
                  _buildAssetItem(
                    context,
                    'Recuperar Senha',
                    'auth_forgot_password.svg',
                    'Forgot password illustration by Storyset',
                    'https://storyset.com/illustration/forgot-password/pana',
                  ),
                  _buildAssetItem(
                    context,
                    'Confirmação de E-mail',
                    'auth_confirmation.svg',
                    'Confirmed illustration by Storyset',
                    'https://storyset.com/illustration/confirmed/pana',
                  ),
                  _buildAssetItem(
                    context,
                    'Nova Senha',
                    'auth_reset_password.svg',
                    'Reset password illustration by Storyset',
                    'https://storyset.com/illustration/reset-password/pana',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            elevation: 0,
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.gavel_outlined, color: colorScheme.primary),
                      const SizedBox(width: 12),
                      Text(
                        'Licença e Atribuição',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Conforme os termos do Storyset (storyset.com/terms), a utilização '
                    'gratuita exige atribuição com link visível. O Olimpus disponibiliza '
                    'esta seção para total transparência e reconhecimento do trabalho '
                    'dos criadores.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCreditItem(
    BuildContext context, {
    required String title,
    required String author,
    required String url,
  }) {
    final theme = Theme.of(context);
    return Row(
      children: [
        const Icon(Icons.link, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '$title — por $author ($url)',
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAssetItem(
    BuildContext context,
    String screen,
    String asset,
    String attributionText,
    String url,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 16,
            color: colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$screen ($asset)',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  attributionText,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
