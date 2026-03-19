import '../models/note_entity.dart';

/// Repository contract (domain): local-first reads + offline-capable writes.
abstract class NotesRepository {
  /// Instant read from SQLite (may be stale vs server; TTL is advisory).
  Future<List<NoteEntity>> getCachedNotes();

  /// Show cache immediately in UI, then refresh from remote in background when online.
  Future<void> refreshNotesInBackground();

  /// Optimistic local insert + enqueue `add_note`.
  Future<void> addNote({required String title, required String body});

  /// Optimistic local toggle + enqueue `like_note`.
  Future<void> toggleLike(String noteId);
}
