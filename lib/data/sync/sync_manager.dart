import '../../core/observability/sync_telemetry.dart';
import '../../domain/models/sync_action_entity.dart';
import '../../domain/models/sync_action_type.dart';
import '../datasources/notes_local_datasource.dart';
import '../datasources/notes_remote_datasource.dart';

typedef IsOnline = Future<bool> Function();

/// Orchestrates durable queue processing with:
/// - **Idempotency**: [SyncActionEntity.id] is sent to remote on every attempt.
/// - **Retry**: one retry after failure with **exponential backoff** (2 attempts total).
/// - **Persistence**: queue lives in SQLite; crashes mid-flight keep the row until success.
/// - **LWW**: after remote success, local merge uses timestamps (see local DS).
class SyncManager {
  SyncManager({
    required NotesLocalDataSource local,
    required NotesRemoteDataSource remote,
    required SyncTelemetry telemetry,
    required IsOnline isOnline,
  })  : _local = local,
        _remote = remote,
        _telemetry = telemetry,
        _isOnline = isOnline;

  final NotesLocalDataSource _local;
  final NotesRemoteDataSource _remote;
  final SyncTelemetry _telemetry;
  final IsOnline _isOnline;

  bool _busy = false;

  /// Process as many queue items as possible while online.
  ///
  /// Re-entrant safe: concurrent callers collapse into one run.
  Future<void> processQueueIfPossible() async {
    if (!await _isOnline()) return;

    if (_busy) return;
    _busy = true;
    try {
      final pending = await _local.getPendingActionsOrdered();
      _telemetry.logQueueSizeChanged(pending.length, reason: 'sync_start');

      // Copy to avoid issues if DB mutates while iterating (dequeue).
      for (final action in List<SyncActionEntity>.from(pending)) {
        // Re-check online between items (airplane mode mid-sync).
        if (!await _isOnline()) {
          _telemetry.logQueueSizeChanged(
            await _local.queueSize(),
            reason: 'went_offline_mid_sync',
          );
          break;
        }
        await _processWithRetry(action);
      }

      _telemetry.logQueueSizeChanged(await _local.queueSize(), reason: 'sync_end');
    } finally {
      _busy = false;
    }
  }

  /// Exponential backoff for the single retry: 500ms, 1s, 2s capped at 8s by attempt index.
  Duration _backoffForRetryAttempt(int retryAttemptIndex) {
    const baseMs = 500;
    final exp = retryAttemptIndex.clamp(0, 4);
    final ms = baseMs * (1 << exp);
    return Duration(milliseconds: ms > 8000 ? 8000 : ms);
  }

  Future<void> _processWithRetry(SyncActionEntity action) async {
    Object? lastError;

    for (var attempt = 0; attempt < 2; attempt++) {
      if (attempt > 0) {
        final delay = _backoffForRetryAttempt(attempt - 1);
        _telemetry.logRetryAttempt(action.id, action.type.wireValue, attempt, delay);
        await Future<void>.delayed(delay);
        if (!await _isOnline()) {
          lastError = StateError('Offline before retry');
          break;
        }
      }

      try {
        final now = DateTime.now().millisecondsSinceEpoch;
        switch (action.type) {
          case SyncActionType.addNote:
            await _executeAdd(action, now);
          case SyncActionType.likeNote:
            await _executeLike(action, now);
        }

        await _local.dequeueAction(action.id);
        _telemetry.logSyncSuccess(action.id, action.type.wireValue);
        return;
      } catch (e) {
        lastError = e;
        _telemetry.logSyncFailure(action.id, action.type.wireValue, e);
      }
    }

    // Still failing after initial + one retry: keep row, bump retry_count for visibility.
    await _local.updateQueueRetry(
      actionId: action.id,
      retryCount: action.retryCount + 1,
      lastError: lastError?.toString(),
    );
  }

  Future<void> _executeAdd(SyncActionEntity action, int nowMs) async {
    final map = NotePayloads.decode(action.payloadJson);
    final noteId = map['noteId'] as String;
    final title = map['title'] as String;
    final body = map['body'] as String;
    final createdAtMs = map['createdAtMs'] as int;
    final updatedAtMs = map['updatedAtMs'] as int;

    final dto = await _remote.addNote(
      idempotencyKey: action.id,
      noteId: noteId,
      title: title,
      body: body,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs,
    );

    await _local.mergeRemoteNoteLww(
      id: dto.id,
      title: dto.title,
      body: dto.body,
      isLiked: dto.isLiked,
      createdAtMs: dto.createdAtMs,
      remoteUpdatedAtMs: dto.updatedAtMs,
      nowMs: nowMs,
    );
  }

  Future<void> _executeLike(SyncActionEntity action, int nowMs) async {
    final map = NotePayloads.decode(action.payloadJson);
    final noteId = map['noteId'] as String;
    final isLiked = map['isLiked'] as bool;
    final updatedAtMs = map['updatedAtMs'] as int;

    final dto = await _remote.setLike(
      idempotencyKey: action.id,
      noteId: noteId,
      isLiked: isLiked,
      updatedAtMs: updatedAtMs,
    );

    await _local.mergeRemoteNoteLww(
      id: dto.id,
      title: dto.title,
      body: dto.body,
      isLiked: dto.isLiked,
      createdAtMs: dto.createdAtMs,
      remoteUpdatedAtMs: dto.updatedAtMs,
      nowMs: nowMs,
    );
  }
}
