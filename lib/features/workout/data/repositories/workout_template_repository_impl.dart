import 'dart:async';

import 'package:olimpus/core/constants/app_constants.dart';
import 'package:olimpus/core/database/exercise_uuid_resolver.dart';
import 'package:olimpus/core/database/sync/sync_queue_service.dart';
import 'package:olimpus/core/utils/uuid_v4.dart';
import 'package:olimpus/features/workout/data/datasources/catalog_revision_store.dart';
import 'package:olimpus/features/workout/data/datasources/exercise_catalog_remote_datasource.dart';
import 'package:olimpus/features/workout/data/datasources/workout_template_local_datasource.dart';
import 'package:olimpus/features/workout/domain/entities/catalog_exercise.dart';
import 'package:olimpus/features/workout/domain/entities/workout_template_entity.dart';
import 'package:olimpus/features/workout/domain/repositories/i_workout_template_repository.dart';

class WorkoutTemplateRepositoryImpl implements IWorkoutTemplateRepository {
  WorkoutTemplateRepositoryImpl({
    required this._localDataSource,
    required this._syncQueueService,
    required this._catalogRevisionStore,
    this._catalogRemoteDataSource,
    this._exerciseUuidResolver,
  });

  final WorkoutTemplateLocalDataSource _localDataSource;
  final SyncQueueService _syncQueueService;
  final CatalogRevisionStore _catalogRevisionStore;
  final IExerciseCatalogRemoteDataSource? _catalogRemoteDataSource;
  final IExerciseUuidResolver? _exerciseUuidResolver;

  @override
  Stream<List<WorkoutTemplateEntity>> watchTemplates(String userId) {
    return _localDataSource.watchTemplates(userId);
  }

  @override
  Future<WorkoutTemplateEntity?> getTemplateById(String templateId) {
    return _localDataSource.getTemplateById(templateId);
  }

  @override
  Future<void> saveTemplate(WorkoutTemplateEntity template) async {
    final result = await _localDataSource.saveTemplate(template);
    final saved = result.savedTemplate;

    // 1. Enfileira o upsert da ficha pai (workout_templates) primeiro por conta da FK/RLS
    await _syncQueueService.enqueue(
      'workout_templates',
      saved.id,
      'upsert',
      <String, dynamic>{
        'id': saved.id,
        'user_id': saved.userId,
        'name': saved.name,
        'description': saved.description,
        'updated_at': saved.updatedAt.toUtc().toIso8601String(),
      },
    );

    // 2. Enfileira deleções de exercícios que foram removidos na edição da ficha
    for (final deletedId in result.deletedExerciseItemIds) {
      await _syncQueueService.enqueue(
        'template_exercises',
        deletedId,
        'delete',
        <String, dynamic>{'id': deletedId},
      );
    }

    // 3. Enfileira upserts dos exercícios da ficha preservando sort_order, target_sets e target_reps
    for (final item in saved.exercises) {
      var remoteExerciseId = item.exerciseId;
      if (!UuidV4.isValid(remoteExerciseId) && _exerciseUuidResolver != null) {
        final resolved = await _exerciseUuidResolver.resolve(
          remoteExerciseId,
          allowRemote: false,
        );
        if (resolved != null && UuidV4.isValid(resolved)) {
          remoteExerciseId = resolved;
        }
      }

      await _syncQueueService.enqueue(
        'template_exercises',
        item.id,
        'upsert',
        <String, dynamic>{
          'id': item.id,
          'template_id': saved.id,
          'exercise_id': remoteExerciseId,
          'sort_order': item.sortOrder,
          'target_sets': item.targetSets,
          'target_reps': item.targetReps,
        },
      );
    }

    unawaited(_tryFlushQueue());
  }

  @override
  Future<void> deleteTemplate(String templateId) async {
    await _localDataSource.deleteTemplate(templateId);

    // No Postgres, `template_exercises.template_id` possui ON DELETE CASCADE.
    await _syncQueueService.enqueue(
      'workout_templates',
      templateId,
      'delete',
      <String, dynamic>{'id': templateId},
    );

    unawaited(_tryFlushQueue());
  }

  @override
  Stream<List<CatalogExercise>> watchCatalogExercises() {
    return _localDataSource.watchCatalogExercises();
  }

  @override
  Future<void> ensureCatalogSynced() async {
    if (_catalogRemoteDataSource == null) return;

    final count = await _localDataSource.countUuidCatalogExercises();
    final storedRevision = _catalogRevisionStore.read();
    if (count >= 10 && storedRevision >= AppConstants.exerciseCatalogRevision) {
      return;
    }

    final entries = await _catalogRemoteDataSource.fetchCatalog();
    if (entries.isNotEmpty) {
      await _localDataSource.upsertCatalogExercises(entries);
      // Só registra a revisão depois que o catálogo foi persistido com sucesso.
      await _catalogRevisionStore.write(AppConstants.exerciseCatalogRevision);
    }
  }

  Future<void> _tryFlushQueue() async {
    try {
      await _syncQueueService.processQueue();
    } on Object {
      // Falha silenciosa: o auto-processor retenta ao reconectar.
    }
  }
}
