import 'dart:async';
import 'dart:math';

import '../../domain/models/note_entity.dart';

/// Remote contract used by [SyncManager]. Implemented as a **mock API** with:
/// - artificial latency
/// - injectable failures (retry demos)
/// - **idempotency**: duplicate keys do not double-apply mutations
abstract class NotesRemoteDataSource {
  Future<List<RemoteNoteDto>> fetchNotes();

  Future<RemoteNoteDto> addNote({
    required String idempotencyKey,
    required String noteId,
    required String title,
    required String body,
    required int createdAtMs,
    required int updatedAtMs,
  });

  Future<RemoteNoteDto> setLike({
    required String idempotencyKey,
    required String noteId,
    required bool isLiked,
    required int updatedAtMs,
  });
}

class RemoteNoteDto {
  const RemoteNoteDto({
    required this.id,
    required this.title,
    required this.body,
    required this.isLiked,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String id;
  final String title;
  final String body;
  final bool isLiked;
  final int createdAtMs;
  final int updatedAtMs;

  NoteEntity toEntity({required int cachedAtMs}) => NoteEntity(
        id: id,
        title: title,
        body: body,
        isLiked: isLiked,
        createdAtMs: createdAtMs,
        updatedAtMs: updatedAtMs,
        cachedAtMs: cachedAtMs,
      );
}

/// In-memory "server" with idempotent mutation endpoints.
class MockNotesRemoteDataSource implements NotesRemoteDataSource {
  MockNotesRemoteDataSource({
    this.latency = const Duration(milliseconds: 350),
    Random? random,
  }) : _random = random ?? Random() {
    _seedInitialNotes();
  }

  final Duration latency;
  final Random _random;

  final Map<String, RemoteNoteDto> _notesById = {};
  final Set<String> _addIdempotency = {};
  final Set<String> _likeIdempotency = {};

  /// When true, the *next* network call fails (then auto-resets unless held).
  bool failNextRequest = false;

  /// Probability [0..1] to fail a request (stress testing retries).
  double flakyProbability = 0;

  Future<void> _delay() => Future<void>.delayed(latency);

  void _seedInitialNotes() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _notesById['seed-welcome'] = RemoteNoteDto(
      id: 'seed-welcome',
      title: 'Welcome (server seed)',
      body: 'This note exists only on the mock server until you refresh online.',
      isLiked: false,
      createdAtMs: now - 120_000,
      updatedAtMs: now - 120_000,
    );
  }

  void _maybeFail() {
    if (failNextRequest) {
      failNextRequest = false;
      throw StateError('Simulated network failure (failNextRequest)');
    }
    if (flakyProbability > 0 && _random.nextDouble() < flakyProbability) {
      throw StateError('Simulated flaky network failure');
    }
  }

  @override
  Future<List<RemoteNoteDto>> fetchNotes() async {
    await _delay();
    _maybeFail();
    return _notesById.values.toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
  }

  @override
  Future<RemoteNoteDto> addNote({
    required String idempotencyKey,
    required String noteId,
    required String title,
    required String body,
    required int createdAtMs,
    required int updatedAtMs,
  }) async {
    await _delay();
    _maybeFail();

    // Idempotency: replays must return the same server-side effect.
    if (_addIdempotency.contains(idempotencyKey)) {
      final existing = _notesById[noteId];
      if (existing == null) {
        // Shouldn't happen if server is consistent; fail loud in mock.
        throw StateError('Idempotent add missing note $noteId');
      }
      return existing;
    }

    _addIdempotency.add(idempotencyKey);
    final dto = RemoteNoteDto(
      id: noteId,
      title: title,
      body: body,
      isLiked: false,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs,
    );
    _notesById[noteId] = dto;
    return dto;
  }

  @override
  Future<RemoteNoteDto> setLike({
    required String idempotencyKey,
    required String noteId,
    required bool isLiked,
    required int updatedAtMs,
  }) async {
    await _delay();
    _maybeFail();

    if (_likeIdempotency.contains(idempotencyKey)) {
      final existing = _notesById[noteId];
      if (existing == null) {
        throw StateError('Idempotent like for unknown note $noteId');
      }
      return existing;
    }
    _likeIdempotency.add(idempotencyKey);

    final prev = _notesById[noteId];
    if (prev == null) {
      throw StateError('Cannot like unknown note $noteId');
    }

    // LWW on server: client wins on tie (>=) so offline edits eventually propagate.
    final clientWins = updatedAtMs >= prev.updatedAtMs;
    final mergedUpdated = clientWins ? updatedAtMs : prev.updatedAtMs;
    final next = RemoteNoteDto(
      id: prev.id,
      title: prev.title,
      body: prev.body,
      isLiked: clientWins ? isLiked : prev.isLiked,
      createdAtMs: prev.createdAtMs,
      updatedAtMs: mergedUpdated,
    );
    _notesById[noteId] = next;
    return next;
  }
}
