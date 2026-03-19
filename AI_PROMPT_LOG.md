# AI Prompt Log (sample)

This file records how the assignment prompt maps to implementation decisions (for coursework / review).

---

## User prompt (abridged)

> Build a production-quality Flutter app demonstrating an Offline-first Sync Queue:
> - Local-first UX, offline writes, durable queue, idempotency, LWW, retry w/ exponential backoff, persistence, observability
> - Riverpod, SQLite, mock/Firebase remote, clean architecture
> - Notes: fetch/add/like, debug Go Offline/Online, README, tests, comments

## Assistant interpretation → implementation

1. **Architecture**: Split `domain` (entities + repository contract), `data` (SQLite + mock remote + `SyncManager`), `presentation` (Riverpod + UI). Repository pattern as the façade.
2. **Idempotency**: `sync_queue.action_id` is the idempotency key; mock server tracks processed keys per mutation class.
3. **Retry**: Strictly **one retry** after failure (`for` loop length 2) with exponential backoff helper.
4. **LWW**: Centralized in `NotesLocalDataSource.mergeRemoteNoteLww` + mock `setLike` server merge.
5. **Observability**: `SyncTelemetry` + `dart:developer` logs; counters surfaced in debug panel.
6. **Connectivity**: `connectivity_plus` + **debug override** state for deterministic demos.
7. **Bonus TTL**: `NotesRepositoryImpl.isCacheStaleForDisplay` + banner in UI.

## Follow-up prompts a team might ask

- “What happens if two devices edit the same note?” → LWW by timestamp today; suggest CRDT or server version next.
- “How do we avoid starving the queue?” → add fair scheduling / priority lanes (likes vs adds).
- “How to test idempotency?” → unit test key format + integration test mock dedupe set.

---

*This is a representative log; your actual chat transcript may differ.*
