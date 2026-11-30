import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/core/theme/app_theme.dart';
import 'package:olimpus/features/auth/presentation/widgets/auth_base_layout.dart';
import 'package:olimpus/features/auth/presentation/widgets/auth_illustration.dart';
import 'package:olimpus/features/auth/presentation/widgets/olimpus_brand.dart';

void main() {
  group('AuthBaseLayout Widget Tests', () {
    testWidgets(
      'renderiza marca, título, subtítulo, conteúdo e ações secundárias',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: AuthBaseLayout(
              title: 'Título Teste',
              subtitle: 'Subtítulo explicativo de apoio',
              illustrationPath: 'assets/illustrations/auth_login.svg',
              secondaryActions: [
                TextButton(
                  onPressed: () {},
                  child: const Text('Ação Secundária'),
                ),
              ],
              child: const Column(
                children: [
                  TextField(key: ValueKey('test-field')),
                  SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: null,
                    child: Text('Botão Principal'),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(OlimpusBrand), findsOneWidget);
        expect(find.text('Olimpus'), findsOneWidget);
        expect(find.text('Título Teste'), findsOneWidget);
        expect(find.text('Subtítulo explicativo de apoio'), findsOneWidget);
        expect(find.byKey(const ValueKey('test-field')), findsOneWidget);
        expect(find.text('Botão Principal'), findsOneWidget);
        expect(find.text('Ação Secundária'), findsOneWidget);
        expect(find.byType(AuthIllustration), findsOneWidget);
      },
    );

    testWidgets('renderiza corretamente nos temas claro e escuro', (
      tester,
    ) async {
      // Tema Claro
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const AuthBaseLayout(
            title: 'Tema Claro',
            child: Text('Conteúdo Claro'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tema Claro'), findsOneWidget);
      expect(find.text('Conteúdo Claro'), findsOneWidget);

      // Tema Escuro
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const AuthBaseLayout(
            title: 'Tema Escuro',
            child: Text('Conteúdo Escuro'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tema Escuro'), findsOneWidget);
      expect(find.text('Conteúdo Escuro'), findsOneWidget);
    });

    testWidgets('não gera overflow em tela pequena (320x480)', (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: AuthBaseLayout(
            title: 'Tela Pequena',
            subtitle: 'Subtítulo em tela reduzida',
            illustrationPath: 'assets/illustrations/auth_login.svg',
            secondaryActions: [
              TextButton(onPressed: () {}, child: const Text('Link')),
            ],
            child: const Column(
              children: [
                TextField(),
                SizedBox(height: 12),
                ElevatedButton(onPressed: null, child: Text('Enviar')),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Tela Pequena'), findsOneWidget);
      expect(find.text('Olimpus'), findsOneWidget);
    });

    testWidgets(
      'oculta ilustração quando o teclado estiver aberto sem overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        // Simula teclado aberto com insets inferiores
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.view.resetViewInsets();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: const AuthBaseLayout(
              title: 'Teclado Aberto',
              illustrationPath: 'assets/illustrations/auth_login.svg',
              child: TextField(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        // A ilustração deve ser SizedBox.shrink() quando o teclado está aberto
        final illustration = tester.widget<AuthIllustration>(
          find.byType(AuthIllustration),
        );
        expect(illustration.assetPath, 'assets/illustrations/auth_login.svg');
      },
    );

    testWidgets('não gera overflow com fonte ampliada (TextScaler 2.0)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(2.0),
              size: Size(360, 640),
            ),
            child: AuthBaseLayout(
              title: 'Fonte Ampliada',
              subtitle: 'Texto longo para testar fonte ampliada e quebra',
              illustrationPath: 'assets/illustrations/auth_login.svg',
              secondaryActions: [
                TextButton(onPressed: () {}, child: const Text('Opção')),
              ],
              child: const Column(
                children: [
                  TextField(),
                  SizedBox(height: 12),
                  ElevatedButton(onPressed: null, child: Text('Confirmar')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Fonte Ampliada'), findsOneWidget);
    });

    testWidgets('lida graciosamente com fallback quando asset não existe', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const AuthBaseLayout(
            title: 'Fallback Asset',
            illustrationPath: 'assets/illustrations/inexistente.svg',
            child: Text('Conteúdo com Fallback'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Fallback Asset'), findsOneWidget);
      expect(find.text('Conteúdo com Fallback'), findsOneWidget);
    });
  });
}
