# Tideline

<img src="https://raw.githubusercontent.com/fcarrascozzo/tideline/main/doc/images/tideline-banner.png" alt="Tideline, an offline-first sync engine for pure Dart" width="100%">

Offline-first sync engine for pure Dart.

[Leia em português](https://github.com/fcarrascozzo/tideline/blob/main/README.pt-BR.md)

## Why

An app that works offline has to record every change locally, send it later, survive
duplicate deliveries and decide what happens when two devices edit the same record.
Tideline aims to be the engine for that, with no dependency on Flutter or on a specific
database or server:

- an outbox of immutable mutations, each with an idempotency key;
- hybrid logical clocks, so changes from different devices have a stable order;
- pluggable conflict resolution;
- storage and transport behind small interfaces, so adapters live in their own packages.

## Status

Available today:

- `Hlc`, `HlcClock` and `Clock`: hybrid logical clock timestamps that never go backwards.
- `Mutation`, `MutationOp`, `MutationStatus` and `MutationStage`: the outbox entry, with a
  sealed lifecycle of five states.
- `SyncState`: the cursor, last timestamp and node id a device keeps between runs.
- `EntityCodec<T>`: the contract that converts your own types to and from plain maps.
- `IdGenerator` and `UuidV7IdGenerator`: creates the mutation ids as UUID v7, with an
  injectable clock and random source.
- `Outbox`, `RecordStore` and `LocalStore`: where a device keeps its queue of mutations,
  its sync state and its current records.
- `InMemoryLocalStore`: a reference implementation that keeps everything in memory.
- `RemoteTransport`, `PushResult`, `RemoteChange`, `PullResult` and
  `TransportException`: the only port that talks to a server, and what it answers.
- `SyncEngine`: the sync cycle. `pushOnce` sends the queue, `pullOnce` applies remote
  changes, `syncOnce` does both and `recoverOrphans` cleans up after a crash.
- `BackoffPolicy`: how long to wait after failed sends.
- `ConflictResolver` and `LastWriterWins`: which of two writes to the same record wins.
  Deletes are kept as tombstones.
- `package:tideline/testing.dart`: a network simulator for tests, with seeded faults and
  virtual time. See [Testing with the simulator](#testing-with-the-simulator).

## Install

```yaml
dependencies:
  tideline: ^1.0.0
```

A complete example is in [example/tideline_example.dart](https://github.com/fcarrascozzo/tideline/blob/main/example/tideline_example.dart).

## Concepts

### Hybrid logical clock

An `Hlc` joins a wall-clock reading in milliseconds, a logical counter and a node id. It
keeps its causal order even when a device clock stops or jumps back. Its text form sorts
as a plain string:

```text
0000018c5f2a-0003-device_7
```

That is 12 hexadecimal digits of time, 4 of counter, and the node id.

### Mutation

A `Mutation` is an immutable record of one local change. Its `id` is generated on the
client and works as an idempotency key, so a server can safely ignore a mutation it
already processed. Its status moves through a small state machine:

```text
Pending -> InFlight -> Acked
                    -> Rejected    (the server refused it for good)
                    -> Failed      (technical failure, can be requeued)
                    -> Pending     (retry, with one more attempt)
```

`Acked` and `Rejected` are final. Any other move throws a `StateError`. `attempts` counts
the sends that ended without success, so a first failure leaves `Failed(1)`.

### Outbox and local store

The outbox is the queue of mutations waiting to be sent. It lives behind two small
interfaces:

- `Outbox` holds the queue and the sync state. It never touches your records.
- `RecordStore` holds the current record of each entity, as plain maps, with the
  timestamp of the last write it accepted. A delete leaves a tombstone with its timestamp.
- `LocalStore` joins both and adds `applyLocal`, which saves the record and queues its
  mutation as one atomic step.

An app with its own typed database implements only `Outbox` and calls `enqueue` inside
the same transaction that writes its data. An app without one can use `InMemoryLocalStore`.
Queuing the same mutation twice does nothing, and a mutation id reused with different
content throws a `StateError`.

To show the state of the queue, ask the outbox:

- `counts()` says how many mutations are in each `MutationStage`: `pending`, `inFlight`,
  `acked`, `rejected` and `failed`. Every stage is in the map, with zero when empty.
- `mutationsIn({MutationStage.failed, MutationStage.rejected})` lists the mutations in
  those stages, oldest first. That is the "3 changes are stuck" screen.
- `requeue(id)` puts a failed mutation back in the queue with its attempts reset. It is
  the way out for one that reached `maxAttempts`. A rejected mutation cannot come back,
  because the server refused it for good.
- `discard(id)` removes a rejected or failed mutation from the queue, for example when the
  user dismisses it. It does not touch the record: the local write stays as it is.
- `purgeAcked()` removes every accepted mutation and says how many. The `SyncEngine` does
  it by itself after each push, so the queue only holds what is still open.

## Usage

```dart
import 'package:tideline/tideline.dart';

void main() {
  final clock = HlcClock(nodeId: 'device_7', clock: const SystemClock());

  final mutation = Mutation.upsert(
    id: '018f3b7e-1c2d-7a4b-8c9d-0123456789ab',
    entity: 'task',
    entityId: 't1',
    payload: {'title': 'Buy milk', 'done': false},
    hlc: clock.send(),
  );

  final acked = mutation.markInFlight().markAcked();

  final label = switch (acked.status) {
    MutationPending() => 'waiting in the outbox',
    MutationInFlight() => 'being sent',
    MutationAcked() => 'accepted by the server',
    MutationRejected(:final reason) => 'refused: $reason',
    MutationFailed(:final attempts) => 'failed after $attempts attempts',
  };

  print(label); // accepted by the server
  print(mutation.toJson()); // the form sent to the server
}
```

The status is a sealed class, so the `switch` needs no default and the compiler warns you
if a case is missing.

To keep the data and the queue together, use a `LocalStore`:

```dart
import 'package:tideline/tideline.dart';

Future<void> main() async {
  final hlcClock = HlcClock(nodeId: 'device_7', clock: const SystemClock());
  final ids = UuidV7IdGenerator(clock: const SystemClock());
  final store = InMemoryLocalStore(nodeId: 'device_7');

  await store.applyLocal(
    Mutation.upsert(
      id: ids.next(),
      entity: 'task',
      entityId: 't1',
      payload: {'title': 'Buy milk'},
      hlc: hlcClock.send(),
    ),
  );

  print(await store.recordOf('task', 't1')); // {title: Buy milk}

  final batch = await store.claimPending(limit: 50);
  print(batch.length); // 1

  await store.markAcked([for (final m in batch) m.id]);
  final stored = await store.mutationOf(batch.first.id);
  print(stored!.status is MutationAcked); // true
}
```

`claimPending` returns the oldest pending mutations first and marks them as in flight, so
two sync cycles never send the same one.

### Sync cycle

The `SyncEngine` moves data between your `LocalStore` and a server, through a
`RemoteTransport` you implement:

- `push` sends a batch and answers one result per mutation: accepted, rejected for
  good, or failed and worth retrying. A call that fails as a whole throws a
  `TransportException`, and the engine fails the whole batch.
- `pull` returns a page of `RemoteChange` values and a cursor. The engine follows the
  pages until the server has no more, and saves the cursor after each page.
- A failed mutation goes back in the queue on the next pass, until it reaches
  `maxAttempts` failed sends. The report says how long to wait, from the
  `BackoffPolicy`. The engine never schedules anything: the app decides when to call it.
- One pass sends at most `batchSize` mutations. `hasMorePending` in the report says if
  the queue still holds pending ones, and then the app should call again right away.
  Mutations that failed in the pass are not pending: they come back at the start of the
  next pass, and `retryAfter` says when to call.
- `rejections` in the push report lists the mutations the server refused for good, each
  with its reason. Tideline does not roll the record back, because it does not keep the
  previous version. Tell the user, or write a corrected value as a new mutation, which has
  a newer timestamp and so wins. `discard(id)` clears the rejected one from the queue.
- The engine removes accepted mutations after each push. Pass `purgeAcked: false` to keep
  them, for example to audit what was sent.
- A pull that throws `HlcException` (`HlcDriftException`) means a timestamp from the server
  is too far ahead of the device clock: the device clock is wrong, or the server issued a
  timestamp in the future. The cursor does not move, so every pull fails until one of the
  two is fixed. Nothing is lost. Tell the user instead of retrying in a loop.

### Conflicts

Every write to a record, local or remote, carries the `Hlc` of its mutation, and the
`RecordStore` asks a `ConflictResolver` whether it replaces the last write it accepted.
The default, `LastWriterWins`, keeps the write with the greatest `Hlc`. A write with the
same `Hlc` does not win: it is the same write coming back, so replays are harmless.

- A remote change older than a local edit loses, and a newer one wins. The local mutation
  stays in the queue either way, because the server must still hear about it.
- A delete is stored as a tombstone with its `Hlc`. An older upsert that arrives later
  does not bring the record back, and a newer one does.
- `PullReport.applied` counts only the changes the store accepted.
- Tombstones are kept forever for now. Pass your own `ConflictResolver` to
  `InMemoryLocalStore` to change the rule.

```dart
import 'package:tideline/tideline.dart';

/// A transport that accepts everything and has nothing to pull.
final class DemoTransport implements RemoteTransport {
  @override
  Future<List<PushResult>> push(List<Mutation> batch) async => [
    for (final mutation in batch) PushAccepted(mutation.id),
  ];

  @override
  Future<PullResult> pull({String? cursor, required int limit}) async =>
      PullResult(changes: const [], nextCursor: cursor ?? 'start');
}

Future<void> main() async {
  final clock = HlcClock(nodeId: 'device_7', clock: const SystemClock());
  final ids = UuidV7IdGenerator(clock: const SystemClock());
  final store = InMemoryLocalStore(nodeId: 'device_7');
  final engine = SyncEngine(
    outbox: store,
    records: store,
    clock: clock,
    transport: DemoTransport(),
  );

  await engine.recoverOrphans(); // once, when the app starts

  await store.applyLocal(
    Mutation.upsert(
      id: ids.next(),
      entity: 'task',
      entityId: 't1',
      payload: {'title': 'Buy milk'},
      hlc: clock.send(),
    ),
  );

  final report = await engine.syncOnce();

  print(report.push.accepted); // 1
  print(report.pull.pages); // 1
  print(report.retryAfter); // 0:00:00.000000
}
```

### Testing with the simulator

`package:tideline/testing.dart` runs several devices and a server in one process, on a
network that breaks calls on purpose. Nothing waits for real: time is virtual, and every
random choice comes from a seed, so a failing run can be repeated.

The network can do four things to a call, each with a chance you set in a `FaultPlan`:

- `dropRequest`: the server never sees the request.
- `dropResponse`: the server applies the request, but the answer is lost. This is the one
  that needs the mutation id to be an idempotency key.
- `duplicate`: the server receives the request twice.
- `delay`: the call fails now, and the request reaches the server later, maybe after a
  newer one.

The `SimulatedServer` accepts each mutation once, by its id, and decides which write wins
by the `Hlc`. A `SimulatedDevice` is a store, a clock and a `SyncEngine` wired to the
network. `settle` turns the faults off and syncs until nothing moves, and `divergences`
lists every record on which a device and the server disagree.

```dart
import 'package:tideline/testing.dart';

Future<void> main() async {
  final network = SimulatedNetwork(
    seed: 42,
    plan: FaultPlan(
      dropRequest: 0.2,
      dropResponse: 0.2,
      duplicate: 0.1,
      delay: 0.1,
    ),
  );
  final phone = SimulatedDevice(nodeId: 'phone', network: network);
  final tablet = SimulatedDevice(nodeId: 'tablet', network: network);

  await phone.upsert('task', 't1', {'title': 'Buy milk'});
  await tablet.upsert('task', 't1', {'title': 'Buy oat milk'});
  await phone.sync();
  await tablet.sync();

  await settle(network, [phone, tablet]);

  print(await divergences(network, [phone, tablet])); // []
  print(await phone.store.recordOf('task', 't1')); // {title: Buy oat milk}
}
```

Run the same scenario over many seeds. When one fails, `divergences` and `settle` put the
seed in the message, and running that seed again repeats the failure.

## Server requirements

Tideline does not ship a server. Whatever server you write has to follow a few rules, and
`SimulatedServer` in `package:tideline/testing.dart` is a working reference:

- **Idempotent by mutation id.** The `id` of a mutation is the idempotency key. A second
  mutation with an id the server already processed is answered as accepted, and not
  applied again.
- **One result per mutation.** `push` answers every mutation of the batch with accepted,
  rejected for good, or failed. A mutation with no answer counts as failed.
- **The `Hlc` decides.** When two writes touch the same record, the one with the greater
  `Hlc` wins, whatever the order they arrived in. Use the same rule as the devices, or
  they will not converge. Compare the timestamps with `Hlc.compareTo`, or as the text
  from `Hlc.encode`, which sorts the same way.
- **Keep deletes as tombstones.** A delete is a write with an `Hlc`. If the server forgets
  it, an older upsert that arrives late brings the record back. Tombstones are kept
  forever for now.
- **A change feed with a cursor.** `pull` returns the changes after an opaque cursor, in
  the order the server accepted them, and always answers with a cursor. Only a write that
  won belongs in the feed. The echo of a device's own writes is harmless.
- **Never issue a timestamp in the future.** A device refuses a page whose timestamp is
  more than a minute ahead of its own clock, and its pull stops until that is fixed.

## Requirements

Dart 3.8 or newer.

## Design notes

- Pure Dart, with `collection` and `uuid` as the only runtime dependencies so far.
- Mutation ids are lowercase UUIDs, so one UUID is always one idempotency key.
- Values are immutable. Every state change returns a new object.
- Errors follow their cause: an `ArgumentError` or `RangeError` for a programming mistake,
  a `FormatException` for untrusted text, a `StateError` for a move the state machine does
  not allow, and a sealed `HlcException` for conditions the caller can recover from.
- The code is written test first.

## Development

```bash
dart pub get
dart format .
dart test
dart analyze
```

## License

MIT. See [LICENSE](https://github.com/fcarrascozzo/tideline/blob/main/LICENSE).
