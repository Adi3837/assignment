import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/notes_repository_impl.dart';
import '../../domain/models/note_entity.dart';
import '../../domain/repositories/notes_repository.dart';
import 'app_providers.dart';

final notesListProvider =
    AsyncNotifierProvider<NotesListNotifier, List<NoteEntity>>(NotesListNotifier.new);

class NotesListNotifier extends AsyncNotifier<List<NoteEntity>> {
  @override
  Future<List<NoteEntity>> build() async {
    final repo = await ref.watch(notesRepositoryProvider.future);
    return repo.getCachedNotes();
  }

  /// Initial load: show SQLite immediately, then background remote refresh + queue drain.
  Future<void> bootstrap() async {
    final repo = await ref.read(notesRepositoryProvider.future);
    state = AsyncValue.data(await repo.getCachedNotes());
    await repo.refreshNotesInBackground();
    await _reloadFromDb(repo);
    ref.invalidate(queueSizeProvider);
  }

  Future<void> refreshManual() async {
    state = const AsyncValue.loading();
    final repo = await ref.read(notesRepositoryProvider.future);
    state = await AsyncValue.guard(() async {
      await repo.refreshNotesInBackground();
      return repo.getCachedNotes();
    });
    ref.invalidate(queueSizeProvider);
  }

  Future<void> addNote({required String title, required String body}) async {
    final repo = await ref.read(notesRepositoryProvider.future);
    await repo.addNote(title: title, body: body);
    await _reloadFromDb(repo);
    ref.invalidate(queueSizeProvider);
  }

  Future<void> toggleLike(String id) async {
    final repo = await ref.read(notesRepositoryProvider.future);
    await repo.toggleLike(id);
    await _reloadFromDb(repo);
    ref.invalidate(queueSizeProvider);
  }

  /// After connectivity changes / sync, re-read local truth.
  Future<void> reloadFromDb() async {
    final repo = await ref.read(notesRepositoryProvider.future);
    await _reloadFromDb(repo);
    ref.invalidate(queueSizeProvider);
  }

  Future<bool> cacheLooksStale(List<NoteEntity> notes) async {
    final repo = await ref.read(notesRepositoryProvider.future);
    if (repo is NotesRepositoryImpl) {
      return repo.isCacheStaleForDisplay(notes);
    }
    return false;
  }

  Future<void> _reloadFromDb(NotesRepository repo) async {
    state = AsyncValue.data(await repo.getCachedNotes());
  }
}
