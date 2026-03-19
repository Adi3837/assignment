import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/idempotency/idempotency_key_generator.dart';
import '../../core/observability/sync_telemetry.dart';
import '../../data/datasources/app_database.dart';
import '../../data/datasources/notes_local_datasource.dart';
import '../../data/datasources/notes_remote_datasource.dart';
import '../../data/repositories/notes_repository_impl.dart';
import '../../data/sync/sync_manager.dart';
import '../../domain/repositories/notes_repository.dart';
import '../services/connectivity_service.dart';

final appDatabaseProvider = FutureProvider<Database>((ref) async {
  return AppDatabase.instance.database;
});

final notesLocalDataSourceProvider = FutureProvider<NotesLocalDataSource>((ref) async {
  final db = await ref.watch(appDatabaseProvider.future);
  return NotesLocalDataSource(db);
});

/// Singleton mock "API" for the whole app session (state survives refreshes).
final mockRemoteDataSourceProvider = Provider<MockNotesRemoteDataSource>((ref) {
  return MockNotesRemoteDataSource();
});

final syncTelemetryProvider = Provider<SyncTelemetry>((ref) => SyncTelemetry());

final idempotencyKeyGeneratorProvider = Provider<IdempotencyKeyGenerator>((ref) {
  return IdempotencyKeyGenerator();
});

final syncManagerProvider = FutureProvider<SyncManager>((ref) async {
  final local = await ref.watch(notesLocalDataSourceProvider.future);
  final remote = ref.watch(mockRemoteDataSourceProvider);
  final telemetry = ref.watch(syncTelemetryProvider);
  final connectivity = ref.watch(connectivityServiceProvider);

  return SyncManager(
    local: local,
    remote: remote,
    telemetry: telemetry,
    isOnline: connectivity.isOnline,
  );
});

final notesRepositoryProvider = FutureProvider<NotesRepository>((ref) async {
  final local = await ref.watch(notesLocalDataSourceProvider.future);
  final remote = ref.watch(mockRemoteDataSourceProvider);
  final sync = await ref.watch(syncManagerProvider.future);
  final idg = ref.watch(idempotencyKeyGeneratorProvider);
  final connectivity = ref.watch(connectivityServiceProvider);

  return NotesRepositoryImpl(
    local: local,
    remote: remote,
    syncManager: sync,
    idempotency: idg,
    isOnline: connectivity.isOnline,
    telemetry: ref.watch(syncTelemetryProvider),
  );
});

final queueSizeProvider = FutureProvider<int>((ref) async {
  final local = await ref.watch(notesLocalDataSourceProvider.future);
  return local.queueSize();
});
