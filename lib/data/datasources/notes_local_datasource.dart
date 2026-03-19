import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../domain/models/note_entity.dart';
import '../../domain/models/sync_action_entity.dart';
import '../../domain/models/sync_action_type.dart';

/// Local persistence: notes + durable sync queue.
class NotesLocalDataSource {
  NotesLocalDataSource(this._db);

  final Database _db;

  static const _notes = 'notes';
  static const _queue = 'sync_queue';

  Future<List<NoteEntity>> getAllNotes() async {
    final rows = await _db.query(_notes, orderBy: 'updated_at_ms DESC');
    return rows.map(_noteFromRow).toList();
  }

  Future<NoteEntity?> getNoteById(String id) async {
    final rows = await _db.query(_notes, where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return _noteFromRow(rows.first);
  }

  Future<void> upsertNote(NoteEntity note) async {
    await _db.insert(
      _notes,
      _noteToRow(note),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteNote(String id) async {
    await _db.delete(_notes, where: 'id = ?', whereArgs: [id]);
  }

  /// Merge remote note using **Last-Write-Wins** on [NoteEntity.updatedAtMs].
  ///
  /// If a local row exists with a newer [updatedAtMs], we **keep local** fields
  /// (still refresh [cachedAtMs] so TTL reflects that we attempted a sync).
  Future<void> mergeRemoteNoteLww({
    required String id,
    required String title,
    required String body,
    required bool isLiked,
    required int createdAtMs,
    required int remoteUpdatedAtMs,
    required int nowMs,
  }) async {
    final existing = await getNoteById(id);
    if (existing == null) {
      await upsertNote(
        NoteEntity(
          id: id,
          title: title,
          body: body,
          isLiked: isLiked,
          createdAtMs: createdAtMs,
          updatedAtMs: remoteUpdatedAtMs,
          cachedAtMs: nowMs,
        ),
      );
      return;
    }

    // LWW: higher updated timestamp wins for conflicting fields.
    if (remoteUpdatedAtMs > existing.updatedAtMs) {
      await upsertNote(
        NoteEntity(
          id: id,
          title: title,
          body: body,
          isLiked: isLiked,
          createdAtMs: createdAtMs,
          updatedAtMs: remoteUpdatedAtMs,
          cachedAtMs: nowMs,
        ),
      );
    } else {
      await upsertNote(existing.copyWith(cachedAtMs: nowMs));
    }
  }

  Future<List<SyncActionEntity>> getPendingActionsOrdered() async {
    final rows = await _db.query(_queue, orderBy: 'created_at_ms ASC');
    return rows.map(_actionFromRow).toList();
  }

  Future<int> queueSize() async {
    final r = await _db.rawQuery('SELECT COUNT(*) as c FROM $_queue');
    return (r.first['c'] as int?) ?? 0;
  }

  Future<void> enqueueAction(SyncActionEntity action) async {
    await _db.insert(
      _queue,
      {
        'action_id': action.id,
        'type': action.type.wireValue,
        'payload_json': action.payloadJson,
        'retry_count': action.retryCount,
        'created_at_ms': action.createdAtMs,
        'last_error': action.lastError,
      },
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  Future<void> dequeueAction(String actionId) async {
    await _db.delete(_queue, where: 'action_id = ?', whereArgs: [actionId]);
  }

  Future<void> updateQueueRetry({
    required String actionId,
    required int retryCount,
    String? lastError,
  }) async {
    await _db.update(
      _queue,
      {
        'retry_count': retryCount,
        'last_error': lastError,
      },
      where: 'action_id = ?',
      whereArgs: [actionId],
    );
  }

  Map<String, Object?> _noteToRow(NoteEntity n) => {
        'id': n.id,
        'title': n.title,
        'body': n.body,
        'is_liked': n.isLiked ? 1 : 0,
        'created_at_ms': n.createdAtMs,
        'updated_at_ms': n.updatedAtMs,
        'cached_at_ms': n.cachedAtMs,
      };

  NoteEntity _noteFromRow(Map<String, Object?> row) {
    return NoteEntity(
      id: row['id']! as String,
      title: row['title']! as String,
      body: row['body']! as String,
      isLiked: (row['is_liked'] as int) == 1,
      createdAtMs: row['created_at_ms']! as int,
      updatedAtMs: row['updated_at_ms']! as int,
      cachedAtMs: row['cached_at_ms']! as int,
    );
  }

  SyncActionEntity _actionFromRow(Map<String, Object?> row) {
    return SyncActionEntity(
      id: row['action_id']! as String,
      type: SyncActionType.fromWire(row['type']! as String),
      payloadJson: row['payload_json']! as String,
      retryCount: row['retry_count']! as int,
      createdAtMs: row['created_at_ms']! as int,
      lastError: row['last_error'] as String?,
    );
  }
}

/// Helpers for typed payloads stored as JSON in the queue.
class NotePayloads {
  static String addNote({
    required String noteId,
    required String title,
    required String body,
    required int createdAtMs,
    required int updatedAtMs,
  }) {
    return jsonEncode({
      'noteId': noteId,
      'title': title,
      'body': body,
      'createdAtMs': createdAtMs,
      'updatedAtMs': updatedAtMs,
    });
  }

  static String likeNote({
    required String noteId,
    required bool isLiked,
    required int updatedAtMs,
  }) {
    return jsonEncode({
      'noteId': noteId,
      'isLiked': isLiked,
      'updatedAtMs': updatedAtMs,
    });
  }

  static Map<String, dynamic> decode(String jsonStr) =>
      jsonDecode(jsonStr) as Map<String, dynamic>;
}
