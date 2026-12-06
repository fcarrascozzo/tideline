## 0.0.1

- Hybrid logical clock: `Hlc`, `HlcClock` and `Clock`.
- Outbox entries: `Mutation` with a sealed `MutationStatus` lifecycle.
- `SyncState`, `EntityCodec` and `IdGenerator` with UUID v7 ids.
- Storage ports `Outbox`, `RecordStore` and `LocalStore`, with an in-memory
  reference implementation.
- Sync cycle: `RemoteTransport`, `SyncEngine` (`pushOnce`, `pullOnce`, `syncOnce`
  and `recoverOrphans`) and `BackoffPolicy`.
- Conflict resolution: `ConflictResolver` and `LastWriterWins`. The `RecordStore` keeps
  the `Hlc` of every write and keeps deletes as tombstones, and the pull counts only the
  changes it accepted.
- Outbox inspection: `MutationStage`, `Mutation.stage`, `Outbox.mutationsIn`,
  `Outbox.counts` and `Outbox.requeue`, plus `PushReport.hasMorePending` to tell the app
  when to call again.
- Network simulator in `package:tideline/testing.dart`: `SimulatedNetwork` with a seed and
  virtual time, `FaultPlan`, `SimulatedServer`, `SimulatedTransport`, `SimulatedDevice`,
  `settle` and `divergences`.
