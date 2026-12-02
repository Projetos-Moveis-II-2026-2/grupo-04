import 'package:flutter/material.dart';

/// Splash screen exibida enquanto o estado de autenticação é resolvido.
///
/// Mantém continuidade visual com a splash nativa gerada pelo
/// `flutter_native_splash` nos modos claro (`#F7FAF7`) e escuro (`#000000`).
class SplashPage extends StatelessWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final backgroundColor = isDark ? Colors.black : const Color(0xFFF7FAF7);
    final logoAsset = isDark
        ? 'assets/branding/olimpus_splash_dark.png'
        : 'assets/branding/olimpus_badge.png';

    return Scaffold(
      backgroundColor: backgroundColor,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: 'Logotipo Olimpus',
              child: Image.asset(
                logoAsset,
                width: 148,
                height: 148,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.fitness_center_rounded,
                    size: 56,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Olimpus',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
                color: isDark ? Colors.white : theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Treinos & Sobrecarga Progressiva',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: isDark
                    ? Colors.white70
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 36),
            CircularProgressIndicator(
              color: isDark
                  ? const Color(0xFFE2B447)
                  : theme.colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }
}
