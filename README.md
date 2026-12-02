# Tideline

Offline-first sync engine for pure Dart.

[Leia em português](README.pt-BR.md)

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
- `Mutation`, `MutationOp` and `MutationStatus`: the outbox entry, with a sealed lifecycle
  of five states.
- `SyncState`: the cursor, last timestamp and node id a device keeps between runs.
- `EntityCodec<T>`: the contract that converts your own types to and from plain maps.

Planned, in this order:

1. Local store and outbox, with an in-memory reference implementation.
1. The sync cycle (push, pull, retry), tested against a fake transport.
1. Last-write-wins conflict resolution and tombstones.
1. A network simulator for tests: latency, drops, duplicates and reordering.
1. Documentation and examples.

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

`Acked` and `Rejected` are final. Any other move throws a `StateError`.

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

## Requirements

Dart 3.14 or newer.

## Design notes

- Pure Dart, with only `collection` as a runtime dependency so far.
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

MIT. See [LICENSE](LICENSE).
