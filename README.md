# Offline-first Sync Queue Demo

Production-style Flutter sample: **local-first reads**, **optimistic offline writes**, a **durable SQLite sync queue**, **idempotent remote replay**, **Last-Write-Wins (LWW)** merges, **one retry with exponential backoff**, and **telemetry** (logs + counters).

## Run

```bash
flutter pub get
flutter run
```

Open the in-app **Debug controls** to force offline/online, fail the next mock request, or tweak flaky probability. Watch **DevTools logging** for the `offline_sync` logger namespace.

## Architecture

```
lib/
├── core/
│   ├── idempotency/          # UUID v4 idempotency keys
│   └── observability/        # SyncTelemetry (counters + developer.log)
├── domain/
│   ├── models/               # NoteEntity, SyncAction*, repository contract
│   └── repositories/
├── data/
│   ├── datasources/          # SQLite (notes + queue), Mock remote API
│   ├── repositories/         # NotesRepositoryImpl (local-first + enqueue)
│   └── sync/
│       └── sync_manager.dart # Queue drain, retry, idempotency wiring
└── presentation/
    ├── providers/            # Riverpod wiring
    ├── screens/
    └── services/             # Connectivity + debug overrides
```

### Data flow

1. **Read path**: UI reads SQLite immediately (`getCachedNotes`). `refreshNotesInBackground` optionally fetches the mock server and **merges with LWW** (`mergeRemoteNoteLww`).
2. **Write path**: Optimistic SQLite update → append row to `sync_queue` with a fresh **idempotency key** (`action_id`) → `SyncManager.processQueueIfPossible()` if online.
3. **Sync path**: For each queue item, execute remote mutation using `idempotencyKey = action_id`. On failure: **one** retry after exponential backoff; if still failing, **keep row** and increment `retry_count` / `last_error`.

### Idempotency

- Each queued mutation has a unique `action_id` (UUID) persisted in SQLite.
- Retries reuse the **same** `action_id`, so the mock server’s dedupe sets guarantee **no double apply**.

### Last-Write-Wins (LWW)

- Every mutation bumps `updatedAtMs` locally.
- On merge (local DS + mock server), the side with the **strictly greater** `updatedAtMs` wins field values; ties on the server like-endpoint use **`>=` so the client wins on equality** (helps offline edits propagate).

**Tradeoff**: wall-clock timestamps are vulnerable to **clock skew**; production systems often prefer **logical clocks** (Lamport/Hybrid Logical Clocks) or server-assigned monotonic versions.

### Retry + backoff

- Per queue item: **2 attempts** (initial + 1 retry).
- Backoff: `500ms * 2^attempt`, capped at `8000ms`.
- **Tradeoff**: fixed caps are simple but not adaptive to server `Retry-After` headers.

### Cache TTL (bonus)

- `NotesRepositoryImpl.cacheTtlMs` (default **2 minutes**) flags “stale cache” for UI when `cachedAtMs` is old. Data is **not deleted**—this nudges refresh while keeping instant SQLite UX.

## Verification checklist

| Scenario | Steps |
|---------|--------|
| Offline add | Debug **Go Offline** → **Add note** → queue grows → logs `enqueue_add_note` |
| Offline like | Like any note offline → `enqueue_like_note` |
| Drain queue | **Go Online** or **Clear override** → queue drains → `sync_success` logs |
| Retry | **Fail next request** while online → watch `retry_attempt` then success or queue retention |
| Persistence | Kill app with pending queue → relaunch → items still present |

## Tests

```bash
flutter test
```

Includes `IdempotencyKeyGenerator` unit tests.

## Limitations / known gaps

- **Mock remote** is in-memory only (resets on cold start unless hydrated from local cache reads).
- **No multi-device conflict UI**—LWW silently chooses a winner.
- **No exponential backoff across process restarts**—failed rows retry immediately on the next online window (still bounded to 2 attempts per drain cycle).
- **No encryption at rest** for SQLite.

## Next steps (real product)

- Replace mock with **Firestore** or REST + real idempotency storage.
- Add **outbox pattern** variants: dependency ordering, compaction of redundant ops, dead-letter queue.
- Use **server timestamps** / **vector clocks** for safer ordering.
- Instrument with **OpenTelemetry** + structured logging.

## AI Prompt Log

See [`AI_PROMPT_LOG.md`](AI_PROMPT_LOG.md) for a sample transcript-style prompt log.
