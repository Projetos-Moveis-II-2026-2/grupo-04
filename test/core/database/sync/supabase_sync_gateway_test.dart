import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:olimpus/core/database/app_database.dart';
import 'package:olimpus/core/database/exercise_uuid_resolver.dart';
import 'package:olimpus/core/database/sync/sync_queue_service.dart';
import 'package:olimpus/core/database/sync/sync_remote_gateway.dart';
import 'package:olimpus/core/utils/uuid_v4.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockUuidResolver extends Mock implements IExerciseUuidResolver {}

void main() {
  late List<Map<String, dynamic>> sentBodies;
  late SupabaseClient client;
  late _MockUuidResolver resolver;
  late SupabaseSyncGateway gateway;

  setUp(() {
    sentBodies = <Map<String, dynamic>>[];
    client = SupabaseClient(
      'https://example.com',
      'public-key',
      httpClient: MockClient((request) async {
        if (request.body.isNotEmpty) {
          final decoded = jsonDecode(request.body);
          if (decoded is Map<String, dynamic>) {
            sentBodies.add(decoded);
          } else if (decoded is List && decoded.isNotEmpty) {
            sentBodies.add(Map<String, dynamic>.from(decoded.first as Map));
          }
        }
        return http.Response(
          '[]',
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );
      }),
    );
    resolver = _MockUuidResolver();
    gateway = SupabaseSyncGateway(client, exerciseUuidResolver: resolver);
  });

  tearDown(() => client.dispose());

  test(
    'traduz slug de exercise_id para UUID no upsert de exercise_sets',
    () async {
      final uuid = UuidV4.generate();
      when(() => resolver.resolve('3_4_Sit-Up', allowRemote: true))
          .thenAnswer((_) async => uuid);

      final payload = <String, dynamic>{
        'id': UuidV4.generate(),
        'session_id': UuidV4.generate(),
        'exercise_id': '3_4_Sit-Up',
        'set_number': 1,
        'weight_kg': 60,
        'reps': 10,
      };

      await gateway.upsert('exercise_sets', payload);

      expect(sentBodies, hasLength(1));
      expect(sentBodies.single['exercise_id'], uuid);
      // Não muta o map recebido.
      expect(payload['exercise_id'], '3_4_Sit-Up');
    },
  );

  test(
    'traduz slug de exercise_id para UUID no upsert de template_exercises',
    () async {
      final uuid = UuidV4.generate();
      when(() => resolver.resolve('Barbell_Squat', allowRemote: true))
          .thenAnswer((_) async => uuid);

      await gateway.upsert('template_exercises', <String, dynamic>{
        'id': UuidV4.generate(),
        'template_id': UuidV4.generate(),
        'exercise_id': 'Barbell_Squat',
        'sort_order': 0,
      });

      expect(sentBodies, hasLength(1));
      expect(sentBodies.single['exercise_id'], uuid);
    },
  );

  test('não chama resolver quando exercise_id já é UUID válido', () async {
    final uuid = UuidV4.generate();

    await gateway.upsert('exercise_sets', <String, dynamic>{
      'id': UuidV4.generate(),
      'session_id': UuidV4.generate(),
      'exercise_id': uuid,
      'set_number': 1,
    });

    expect(sentBodies.single['exercise_id'], uuid);
    verifyNever(
      () => resolver.resolve(any(), allowRemote: any(named: 'allowRemote')),
    );
  });

  test('mantém série na SyncQueue quando slug não resolve e envia no próximo flush', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final setId = UuidV4.generate();
    final sessionId = UuidV4.generate();
    final uuid = UuidV4.generate();
    final now = DateTime.now().toUtc();

    await db
        .into(db.exerciseSets)
        .insert(
          ExerciseSetsCompanion.insert(
            id: setId,
            sessionId: sessionId,
            exerciseId: '3_4_Sit-Up',
            setNumber: 1,
            weightKg: const Value(50),
            reps: const Value(12),
            completed: const Value(true),
            createdAt: now,
            updatedAt: now,
          ),
        );

    final syncQueue = SyncQueueService(
      db,
      gateway: gateway,
      retryScheduler: (_, _) {},
    );
    await syncQueue.enqueue('exercise_sets', setId, 'upsert', {
      'id': setId,
      'session_id': sessionId,
      'exercise_id': '3_4_Sit-Up',
      'set_number': 1,
      'weight_kg': 50,
      'reps': 12,
      'completed': true,
    });

    // 1ª tentativa: não conseguiu resolver UUID -> fica na fila, não perde a série.
    when(() => resolver.resolve('3_4_Sit-Up', allowRemote: true))
        .thenAnswer((_) async => null);
    await syncQueue.processQueue();

    final pending = await db.select(db.syncQueue).get();
    expect(pending, hasLength(1));
    expect(pending.single.retryCount, 1);
    expect(sentBodies, isEmpty);

    // 2ª tentativa: agora resolveu UUID -> envia ao Supabase e marca synced.
    when(() => resolver.resolve('3_4_Sit-Up', allowRemote: true))
        .thenAnswer((_) async => uuid);
    await syncQueue.processQueue();

    expect(await db.select(db.syncQueue).get(), isEmpty);
    expect(sentBodies, hasLength(1));
    expect(sentBodies.single['exercise_id'], uuid);

    // Registro local mantém exerciseId original em slug e agora está synced=true.
    final localSet = await (db.select(
      db.exerciseSets,
    )..where((s) => s.id.equals(setId))).getSingle();
    expect(localSet.exerciseId, '3_4_Sit-Up');
    expect(localSet.synced, isTrue);
  });
}
