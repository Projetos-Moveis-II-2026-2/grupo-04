import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/core/theme/app_theme.dart';
import 'package:olimpus/features/auth/presentation/pages/splash_page.dart';
import 'package:olimpus/features/auth/presentation/widgets/olimpus_brand.dart';

void main() {
  group('SplashPage & OlimpusBrand Branding Tests', () {
    testWidgets('SplashPage no tema claro usa fundo #F7FAF7 e logo badge', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light, home: const SplashPage()),
      );
      await tester.pump();

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, const Color(0xFFF7FAF7));
      expect(find.text('Olimpus'), findsOneWidget);
      expect(find.text('Treinos & Sobrecarga Progressiva'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      final image = tester.widget<Image>(find.byType(Image));
      final provider = image.image as AssetImage;
      expect(provider.assetName, 'assets/branding/olimpus_badge.png');
    });

    testWidgets('SplashPage no tema escuro usa fundo preto e logo dark', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.dark, home: const SplashPage()),
      );
      await tester.pump();

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, Colors.black);

      final image = tester.widget<Image>(find.byType(Image));
      final provider = image.image as AssetImage;
      expect(provider.assetName, 'assets/branding/olimpus_splash_dark.png');
    });

    testWidgets('OlimpusBrand exibe logo oficial em modo normal e compacto', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: Column(
              children: [OlimpusBrand(), OlimpusBrand(compact: true)],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(Image), findsNWidgets(2));
      expect(find.text('Olimpus'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });
}
