import 'package:flutter_test/flutter_test.dart';
import 'package:olimpus/core/ai/ai_response_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  late SharedPreferencesAiResponseCache cache;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    cache = SharedPreferencesAiResponseCache(prefs);
  });

  test('salva e recupera payload por (namespace, userId, exerciseId) com TTL de 7 dias', () async {
    final fetchedAt = DateTime.utc(2026, 11, 20, 12, 0);

    await cache.write(
      namespace: 'load_suggestion',
      userId: 'user-1',
      exerciseId: 'ex-uuid-1',
      data: const {'suggest_increase': true, 'recommendation': 'Suba 2,5 kg'},
      fetchedAt: fetchedAt,
    );

    final entry = cache.read(
      namespace: 'load_suggestion',
      userId: 'user-1',
      exerciseId: 'ex-uuid-1',
    );

    expect(entry, isNotNull);
    expect(entry!.data['suggest_increase'], isTrue);
    expect(entry.data['recommendation'], 'Suba 2,5 kg');
    expect(entry.fetchedAt, fetchedAt);
    expect(entry.nextAvailableAt, DateTime.utc(2026, 11, 27, 12, 0));
    expect(entry.isFreshAt(DateTime.utc(2026, 11, 26, 23, 59)), isTrue);
    expect(entry.isFreshAt(DateTime.utc(2026, 11, 27, 12, 0)), isFalse);
  });

  test('isola entradas por namespace, usuário e exercício', () async {
    final now = DateTime.utc(2026, 11, 20);
    await cache.write(
      namespace: 'load_suggestion',
      userId: 'user-1',
      exerciseId: 'ex-1',
      data: const {'recommendation': 'A'},
      fetchedAt: now,
    );

    expect(
      cache.read(
        namespace: 'exercise_substitute',
        userId: 'user-1',
        exerciseId: 'ex-1',
      ),
      isNull,
    );
    expect(
      cache.read(
        namespace: 'load_suggestion',
        userId: 'user-2',
        exerciseId: 'ex-1',
      ),
      isNull,
    );
    expect(
      cache.read(
        namespace: 'load_suggestion',
        userId: 'user-1',
        exerciseId: 'ex-2',
      ),
      isNull,
    );
  });

  test('ignora JSON corrompido sem lançar exceção', () async {
    final key = SharedPreferencesAiResponseCache.buildKey(
      namespace: 'load_suggestion',
      userId: 'user-1',
      exerciseId: 'ex-1',
    );
    await prefs.setString(key, '{json invalido');

    expect(
      cache.read(
        namespace: 'load_suggestion',
        userId: 'user-1',
        exerciseId: 'ex-1',
      ),
      isNull,
    );
  });

  test('remove apaga a entrada salva', () async {
    final now = DateTime.utc(2026, 11, 20);
    await cache.write(
      namespace: 'load_suggestion',
      userId: 'user-1',
      exerciseId: 'ex-1',
      data: const {'recommendation': 'A'},
      fetchedAt: now,
    );

    await cache.remove(
      namespace: 'load_suggestion',
      userId: 'user-1',
      exerciseId: 'ex-1',
    );

    expect(
      cache.read(
        namespace: 'load_suggestion',
        userId: 'user-1',
        exerciseId: 'ex-1',
      ),
      isNull,
    );
  });
}
