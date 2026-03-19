import 'dart:developer' as developer;

/// Central place for **sync observability**: structured logs + counters.
///
/// In production you might forward these to Firebase Crashlytics, Datadog, etc.
class SyncTelemetry {
  SyncTelemetry();

  int queueSize = 0;
  int syncSuccessCount = 0;
  int syncFailureCount = 0;
  int retryAttemptCount = 0;

  void logQueueSizeChanged(int newSize, {String? reason}) {
    final prev = queueSize;
    queueSize = newSize;
    developer.log(
      '[SyncTelemetry] queue_size $prev -> $newSize'
      '${reason != null ? ' ($reason)' : ''}',
      name: 'offline_sync',
    );
  }

  void logSyncSuccess(String actionId, String type) {
    syncSuccessCount++;
    developer.log(
      '[SyncTelemetry] sync_success type=$type actionId=$actionId '
      '(total_success=$syncSuccessCount)',
      name: 'offline_sync',
    );
  }

  void logSyncFailure(String actionId, String type, Object error) {
    syncFailureCount++;
    developer.log(
      '[SyncTelemetry] sync_failure type=$type actionId=$actionId '
      'error=$error (total_failure=$syncFailureCount)',
      name: 'offline_sync',
      level: 1000, // warning-ish in devtools
    );
  }

  void logRetryAttempt(String actionId, String type, int attemptIndex, Duration delay) {
    retryAttemptCount++;
    developer.log(
      '[SyncTelemetry] retry_attempt type=$type actionId=$actionId '
      'attempt=$attemptIndex after=${delay.inMilliseconds}ms '
      '(total_retry_logs=$retryAttemptCount)',
      name: 'offline_sync',
    );
  }

  Map<String, int> snapshotCounters() => {
        'queue_size': queueSize,
        'sync_success': syncSuccessCount,
        'sync_failure': syncFailureCount,
        'retry_logs': retryAttemptCount,
      };
}
