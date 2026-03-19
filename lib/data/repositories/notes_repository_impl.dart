import '../../core/idempotency/idempotency_key_generator.dart';
import '../../core/observability/sync_telemetry.dart';
import '../../domain/models/note_entity.dart';
import '../../domain/models/sync_action_entity.dart';
import '../../domain/models/sync_action_type.dart';
import '../../domain/repositories/notes_repository.dart';
import '../datasources/notes_local_datasource.dart';
import '../datasources/notes_remote_datasource.dart';
import '../sync/sync_manager.dart';

/// Default TTL for cached remote rows: 2 minutes (bonus requirement).
///
/// TTL does **not** delete data; it flags staleness so UI can still show instant
/// cache while nudging a background refresh.
const int defaultNotesCacheTtlMs = 2 * 60 * 1000;

typedef IsOnline = Future<bool> Function();

/// Repository implementation: **local-first** reads, optimistic writes, sync via queue.
class NotesRepositoryImpl implements NotesRepository {
  NotesRepositoryImpl({
    required NotesLocalDataSource local,
    required NotesRemoteDataSource remote,
    required SyncManager syncManager,
    required IdempotencyKeyGenerator idempotency,
    required IsOnline isOnline,
    required SyncTelemetry telemetry,
    this.cacheTtlMs = defaultNotesCacheTtlMs,
  })  : _local = local,
        _remote = remote,
        _sync = syncManager,
        _idempotency = idempotency,
        _isOnline = isOnline,
        _telemetry = telemetry;

  final NotesLocalDataSource _local;
  final NotesRemoteDataSource _remote;
  final SyncManager _sync;
  final IdempotencyKeyGenerator _idempotency;
  final IsOnline _isOnline;
  final SyncTelemetry _telemetry;
  final int cacheTtlMs;

  @override
  Future<List<NoteEntity>> getCachedNotes() => _local.getAllNotes();

  /// Whether the newest [cachedAtMs] in the list is older than [cacheTtlMs].
  ///
  /// Used by UI to show a "stale cache" hint (bonus).
  Future<bool> isCacheStaleForDisplay(List<NoteEntity> notes) async {
    if (notes.isEmpty) return false;
    final newest = notes.map((n) => n.cachedAtMs).reduce((a, b) => a > b ? a : b);
    final age = DateTime.now().millisecondsSinceEpoch - newest;
    return age > cacheTtlMs;
  }

  @override
  Future<void> refreshNotesInBackground() async {
    // Always cheap: read local.
    // Remote refresh only when "online" — still non-blocking for caller.
    if (!await _isOnline()) return;

    try {
      final remote = await _remote.fetchNotes();
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final dto in remote) {
        // LWW merge path for server truth vs local optimistic edits.
        await _local.mergeRemoteNoteLww(
          id: dto.id,
          title: dto.title,
          body: dto.body,
          isLiked: dto.isLiked,
          createdAtMs: dto.createdAtMs,
          remoteUpdatedAtMs: dto.updatedAtMs,
          nowMs: now,
        );
      }
    } catch (_) {
      // Background refresh failures should not break UX; queue sync still handles writes.
    }

    await _sync.processQueueIfPossible();
  }

  @override
  Future<void> addNote({required String title, required String body}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final noteId = _idempotency.nextKey(); // stable note id
    final actionId = _idempotency.nextKey(); // idempotency key != note id (clearer in logs)

    final note = NoteEntity(
      id: noteId,
      title: title,
      body: body,
      isLiked: false,
      createdAtMs: now,
      updatedAtMs: now,
      cachedAtMs: now,
    );

    await _local.upsertNote(note);
    await _local.enqueueAction(
      SyncActionEntity(
        id: actionId,
        type: SyncActionType.addNote,
        payloadJson: NotePayloads.addNote(
          noteId: noteId,
          title: title,
          body: body,
          createdAtMs: now,
          updatedAtMs: now,
        ),
        retryCount: 0,
        createdAtMs: now,
      ),
    );

    _telemetry.logQueueSizeChanged(await _local.queueSize(), reason: 'enqueue_add_note');

    await _sync.processQueueIfPossible();
  }

  @override
  Future<void> toggleLike(String noteId) async {
    final existing = await _local.getNoteById(noteId);
    if (existing == null) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final next = existing.copyWith(
      isLiked: !existing.isLiked,
      updatedAtMs: now,
      cachedAtMs: now,
    );

    await _local.upsertNote(next);

    final actionId = _idempotency.nextKey();
    await _local.enqueueAction(
      SyncActionEntity(
        id: actionId,
        type: SyncActionType.likeNote,
        payloadJson: NotePayloads.likeNote(
          noteId: noteId,
          isLiked: next.isLiked,
          updatedAtMs: now,
        ),
        retryCount: 0,
        createdAtMs: now,
      ),
    );

    _telemetry.logQueueSizeChanged(await _local.queueSize(), reason: 'enqueue_like_note');

    await _sync.processQueueIfPossible();
  }
}
