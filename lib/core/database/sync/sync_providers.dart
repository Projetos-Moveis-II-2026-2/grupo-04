import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:olimpus/core/database/exercise_uuid_resolver.dart';
import 'package:olimpus/core/database/sync/initial_sync_service.dart';
import 'package:olimpus/core/database/sync/sync_queue_service.dart';
import 'package:olimpus/core/database/sync/sync_remote_gateway.dart';
import 'package:olimpus/core/providers.dart';
import 'package:olimpus/features/workout/data/datasources/exercise_catalog_remote_datasource.dart';
import 'package:olimpus/features/workout/data/datasources/supabase_workout_datasource.dart';
import 'package:olimpus/features/workout/presentation/providers/workout_template_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final exerciseCatalogRemoteDataSourceProvider =
    Provider<IExerciseCatalogRemoteDataSource>((ref) {
      return SupabaseExerciseCatalogRemoteDataSource(
        ref.watch(supabaseClientProvider),
      );
    });

/// Resolvedor único e reutilizável de ID local/slug -> UUID remoto de exercício.
final exerciseUuidResolverProvider = Provider<IExerciseUuidResolver>((ref) {
  return ExerciseUuidResolver(
    ref.watch(appDatabaseProvider),
    remoteDataSource: ref.watch(exerciseCatalogRemoteDataSourceProvider),
  );
});

final syncRemoteGatewayProvider = Provider<SyncRemoteGateway>((ref) {
  return SupabaseSyncGateway(
    ref.watch(supabaseClientProvider),
    exerciseUuidResolver: ref.watch(exerciseUuidResolverProvider),
  );
});

final syncQueueServiceProvider = Provider<SyncQueueService>((ref) {
  final service = SyncQueueService(
    ref.watch(appDatabaseProvider),
    gateway: ref.watch(syncRemoteGatewayProvider),
  );
  ref.onDispose(() {
    service.onGiveUp = null;
  });
  return service;
});

/// Drena a fila automaticamente quando a conexão volta (e no boot se online).
final syncQueueAutoProcessorProvider = Provider<void>((ref) {
  final service = ref.watch(syncQueueServiceProvider);

  void drainIfOnline(bool? online) {
    if (online ?? false) {
      unawaited(_safeDrain(service));
    }
  }

  ref.listen(connectivityProvider, (_, next) => drainIfOnline(next.value));
  drainIfOnline(ref.read(connectivityProvider).value);
});

/// Garante que o auto-processor existe enquanto o app está vivo.
final appLifecycleSyncBindingProvider = Provider<void>((ref) {
  ref.watch(syncQueueAutoProcessorProvider);
});

// ── Pull inicial (#25) ──────────────────────────────────────────

final cloudPullDataSourceProvider = Provider<CloudPullDataSource>((ref) {
  return SupabaseCloudPullDataSource(ref.watch(supabaseClientProvider));
});

final initialSyncServiceProvider = FutureProvider<InitialSyncService>((
  ref,
) async {
  final prefs = ref.watch(sharedPreferencesProvider);
  return InitialSyncService(
    ref.watch(appDatabaseProvider),
    dataSource: ref.watch(cloudPullDataSourceProvider),
    stateStore: SharedPreferencesInitialPullStateStore(prefs),
  );
});

/// Executa o pull inicial e sincroniza o catálogo de exercícios quando existe
/// sessão autenticada (restaurada no boot ou login), sem bloquear a UI, e retenta
/// a sincronização do catálogo assim que a conectividade de rede voltar.
final authSyncBindingProvider = Provider<void>((ref) {
  final client = ref.watch(supabaseClientProvider);

  Future<void> syncFor(Session? session) async {
    if (session?.user.id == null) return;
    try {
      final service = await ref.read(initialSyncServiceProvider.future);
      await service.pullInitial();
    } on Object catch (e) {
      debugPrint('Pull inicial falhou: $e');
    }

    try {
      await ref.read(workoutTemplateRepositoryProvider).ensureCatalogSynced();
    } on Object catch (e) {
      debugPrint('ensureCatalogSynced falhou: $e');
    }
  }

  unawaited(syncFor(client.auth.currentSession));
  client.auth.onAuthStateChange.listen((event) {
    final e = event.event;
    if (e == AuthChangeEvent.signedIn || e == AuthChangeEvent.initialSession) {
      unawaited(syncFor(event.session));
    }
  });

  ref.listen(connectivityProvider, (_, next) {
    if (next.value ?? false) {
      final session = client.auth.currentSession;
      if (session?.user.id != null) {
        unawaited(() async {
          try {
            await ref
                .read(workoutTemplateRepositoryProvider)
                .ensureCatalogSynced();
          } on Object catch (e) {
            debugPrint('ensureCatalogSynced ao reconectar falhou: $e');
          }
        }());
      }
    }
  });
});

Future<void> _safeDrain(SyncQueueService service) async {
  try {
    await service.processQueue();
  } on Object {
    // Falha programática não deve derrubar o app; o próximo ciclo tenta de novo.
  }
}

/// SharedPreferences implementa a bandeira `hasPulledInitial`.
class SharedPreferencesInitialPullStateStore implements InitialPullStateStore {
  SharedPreferencesInitialPullStateStore(
    this._prefs, {
    this.key = 'hasPulledInitial',
  });

  final SharedPreferences _prefs;
  final String key;

  @override
  Future<bool> hasPulled() async => _prefs.getBool(key) ?? false;

  @override
  Future<void> markPulled() => _prefs.setBool(key, true);
}
