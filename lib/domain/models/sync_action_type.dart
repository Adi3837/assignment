enum SyncActionType {
  addNote('add_note'),
  likeNote('like_note');

  const SyncActionType(this.wireValue);
  final String wireValue;

  static SyncActionType fromWire(String v) {
    return SyncActionType.values.firstWhere(
      (e) => e.wireValue == v,
      orElse: () => throw ArgumentError('Unknown sync action: $v'),
    );
  }
}
