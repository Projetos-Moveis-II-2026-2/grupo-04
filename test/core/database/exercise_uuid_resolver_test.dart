import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:olimpus/core/database/app_database.dart';
import 'package:olimpus/core/database/exercise_uuid_resolver.dart';
import 'package:olimpus/core/utils/uuid_v4.dart';
import 'package:olimpus/features/workout/data/datasources/exercise_catalog_remote_datasource.dart';

class _MockCatalogRemote extends Mock
    implements IExerciseCatalogRemoteDataSource {}

void main() {
  late AppDatabase db;
  late _MockCatalogRemote remote;
  late ExerciseUuidResolver resolver;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    remote = _MockCatalogRemote();
    resolver = ExerciseUuidResolver(db, remoteDataSource: remote);
  });

  tearDown(() => db.close());

  test('retorna imediatamente quando o valor já é UUID válido', () async {
    final uuid = UuidV4.generate();

    final result = await resolver.resolve(uuid);

    expect(result, uuid);
    verifyNever(() => remote.resolveExerciseUuid(any()));
  });

  test('retorna null para string vazia ou só espaços', () async {
    expect(await resolver.resolve(''), isNull);
    expect(await resolver.resolve('   '), isNull);
    verifyNever(() => remote.resolveExerciseUuid(any()));
  });

  test(
    'resolve localmente via remoteId sem chamar remoto quando id local é slug',
    () async {
      final uuid = UuidV4.generate();
      await db
          .into(db.exerciseLibraryTable)
          .insert(
            ExerciseLibraryTableCompanion.insert(
              id: '3_4_Sit-Up',
              remoteId: Value(uuid),
              externalId: '3_4_Sit-Up',
              name: 'Abdominal 3/4',
              updatedAt: DateTime.now().toUtc(),
            ),
          );

      final result = await resolver.resolve('3_4_Sit-Up');

      expect(result, uuid);
      verifyNever(() => remote.resolveExerciseUuid(any()));
    },
  );

  test('resolve localmente via id UUID quando busca é feita pelo externalId (slug)', () async {
    final uuid = UuidV4.generate();
    await db
        .into(db.exerciseLibraryTable)
        .insert(
          ExerciseLibraryTableCompanion.insert(
            id: uuid,
            remoteId: const Value(null),
            externalId: '3_4_Sit-Up',
            name: 'Abdominal 3/4',
            updatedAt: DateTime.now().toUtc(),
          ),
        );

    final result = await resolver.resolve('3_4_Sit-Up');

    expect(result, uuid);
    verifyNever(() => remote.resolveExerciseUuid(any()));
  });

  test(
    'com allowRemote=false não acessa remoto quando catálogo local só tem slug',
    () async {
      await db
          .into(db.exerciseLibraryTable)
          .insert(
            ExerciseLibraryTableCompanion.insert(
              id: '3_4_Sit-Up',
              externalId: '3_4_Sit-Up',
              name: 'Abdominal 3/4',
              updatedAt: DateTime.now().toUtc(),
            ),
          );

      final result = await resolver.resolve('3_4_Sit-Up', allowRemote: false);

      expect(result, isNull);
      verifyNever(() => remote.resolveExerciseUuid(any()));
    },
  );

  test('faz fallback remoto, grava remoteId localmente e preserva id local em slug', () async {
    final uuid = UuidV4.generate();
    await db
        .into(db.exerciseLibraryTable)
        .insert(
          ExerciseLibraryTableCompanion.insert(
            id: '3_4_Sit-Up',
            externalId: '3_4_Sit-Up',
            name: 'Abdominal 3/4',
            updatedAt: DateTime.now().toUtc(),
          ),
        );
    when(() => remote.resolveExerciseUuid('3_4_Sit-Up'))
        .thenAnswer((_) async => uuid);

    final first = await resolver.resolve('3_4_Sit-Up');
    expect(first, uuid);
    verify(() => remote.resolveExerciseUuid('3_4_Sit-Up')).called(1);

    // ID local permanece slug, mas remoteId foi cacheado localmente.
    final row = await (db.select(
      db.exerciseLibraryTable,
    )..where((e) => e.externalId.equals('3_4_Sit-Up'))).getSingle();
    expect(row.id, '3_4_Sit-Up');
    expect(row.remoteId, uuid);

    // Segunda chamada resolve 100% offline pelo banco local.
    final second = await resolver.resolve('3_4_Sit-Up', allowRemote: false);
    expect(second, uuid);
    verifyNoMoreInteractions(remote);
  });

  test(
    'retorna null quando nem banco local nem remoto encontram UUID',
    () async {
      when(() => remote.resolveExerciseUuid('desconhecido'))
          .thenAnswer((_) async => null);

      expect(await resolver.resolve('desconhecido'), isNull);
    },
  );

  test('propaga erro de rede do remoto para o chamador tratar', () async {
    when(() => remote.resolveExerciseUuid('3_4_Sit-Up'))
        .thenThrow(const SocketException('offline'));

    await expectLater(
      resolver.resolve('3_4_Sit-Up'),
      throwsA(isA<SocketException>()),
    );
  });
}
