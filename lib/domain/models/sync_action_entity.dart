import 'sync_action_type.dart';

/// One durable unit of work in the offline sync queue.
///
/// [id] doubles as the **idempotency key** sent to the remote layer on every
/// attempt (initial + retries) so duplicates cannot create extra side effects.
class SyncActionEntity {
  const SyncActionEntity({
    required this.id,
    required this.type,
    required this.payloadJson,
    required this.retryCount,
    required this.createdAtMs,
    this.lastError,
  });

  final String id;
  final SyncActionType type;

  /// Opaque JSON string (decoded by sync layer / remote).
  final String payloadJson;
  final int retryCount;
  final int createdAtMs;
  final String? lastError;
}
