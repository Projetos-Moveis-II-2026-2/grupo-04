@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'helpers/local_supabase.dart';
import 'helpers/test_env.dart';

void main() {
  group(
    'Exclusão de ficha no Supabase com sessões (#133)',
    skip: supabaseSkipReasonOrNull,
    () {
      late LocalSupabase localSupabase;
      late TestUser user;

      setUpAll(() {
        localSupabase = LocalSupabase();
      });

      tearDownAll(() async {
        await localSupabase.dispose();
      });

      setUp(() async {
        user = await localSupabase.createUser();
      });

      test('excluir ficha com histórico de sessões preserva as sessões com template_id nulo no Supabase', () async {
        final templateId = randomUuid();
        final sessionId = randomUuid();

        // 1. Cria ficha
        await user.client.from('workout_templates').insert({
          'id': templateId,
          'user_id': user.id,
          'name': 'Treino A - Hipertrofia',
        });

        // 2. Cria sessão concluída vinculada à ficha
        final now = DateTime.now().toUtc();
        await user.client.from('workout_sessions').insert({
          'id': sessionId,
          'user_id': user.id,
          'template_id': templateId,
          'started_at': now.toIso8601String(),
          'completed_at': now
              .add(const Duration(minutes: 45))
              .toIso8601String(),
          'total_volume_kg': 500.0,
        });

        // 3. Exclui a ficha no Supabase
        await user.client
            .from('workout_templates')
            .delete()
            .eq('id', templateId);

        // 4. A ficha não deve mais existir
        final templates = await user.client
            .from('workout_templates')
            .select()
            .eq('id', templateId);
        expect(templates, isEmpty);

        // 5. A sessão concluída DEVE continuar existindo, mas com template_id nulo
        final session = await user.client
            .from('workout_sessions')
            .select()
            .eq('id', sessionId)
            .single();
        expect(session['template_id'], isNull);
        expect(session['completed_at'], isNotNull);
      });
    },
  );
}
