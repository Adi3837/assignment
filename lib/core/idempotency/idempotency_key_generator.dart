import 'package:uuid/uuid.dart';

/// Generates **client-issued idempotency keys** for sync queue actions.
///
/// Why UUID v4 (random)?
/// - Globally unique without a central coordinator.
/// - Stable across retries: the same [SyncAction] row reuses the same key,
///   so the mock server (or a real API) can dedupe and avoid double-writes.
///
/// **Important:** idempotency is a *protocol* contract: the server must honor
/// the key (e.g. store `(userId, idempotencyKey) -> result`). This class only
/// produces keys; enforcement happens in [MockNotesRemoteDataSource].
class IdempotencyKeyGenerator {
  IdempotencyKeyGenerator({Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final Uuid _uuid;

  /// Cryptographically strong random UUID (v4).
  String nextKey() => _uuid.v4();
}
