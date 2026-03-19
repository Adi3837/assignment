/// Domain model for a note shown in the UI.
///
/// [updatedAtMs] participates in **Last-Write-Wins (LWW)** merges:
/// when the same logical note exists locally and on the server, we keep the
/// revision with the **greater** [updatedAtMs]. See repository + remote DTO
/// comments for edge cases (clock skew, offline edits).
class NoteEntity {
  const NoteEntity({
    required this.id,
    required this.title,
    required this.body,
    required this.isLiked,
    required this.createdAtMs,
    required this.updatedAtMs,
    required this.cachedAtMs,
  });

  final String id;
  final String title;
  final String body;
  final bool isLiked;
  final int createdAtMs;
  final int updatedAtMs;

  /// When this row was last written to the local SQLite cache (fetch or local edit).
  /// Used for **TTL** (time-to-live) of cached remote data.
  final int cachedAtMs;

  NoteEntity copyWith({
    String? id,
    String? title,
    String? body,
    bool? isLiked,
    int? createdAtMs,
    int? updatedAtMs,
    int? cachedAtMs,
  }) {
    return NoteEntity(
      id: id ?? this.id,
      title: title ?? this.title,
      body: body ?? this.body,
      isLiked: isLiked ?? this.isLiked,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      cachedAtMs: cachedAtMs ?? this.cachedAtMs,
    );
  }
}
