import 'package:collection/collection.dart';

import '../mutation/json_payload.dart';
import '../mutation/mutation.dart';
import '../mutation/mutation_status.dart';
import '../sync/sync_state.dart';
import 'local_store.dart';

/// A [LocalStore] that keeps everything in memory.
///
/// It is the reference implementation of the contract and is handy for testing
/// an app without a database. Nothing is saved when the process ends.
final class InMemoryLocalStore implements LocalStore {
  /// Creates an empty store for the device [nodeId].
  InMemoryLocalStore({required String nodeId})
    : _state = SyncState.initial(nodeId: nodeId);

  static const DeepCollectionEquality _equality = DeepCollectionEquality();

  /// The error recorded when a crash interrupts a send that hit the limit.
  static const String _interrupted = 'Interrupted before the server answered';

  /// The current records, by entity name and record id.
  final Map<(String, String), Map<String, Object?>> _records = {};

  /// Every mutation applied, by mutation id.
  final Map<String, Mutation> _outbox = {};

  /// The saved sync state. Starts as the initial state of this device.
  SyncState _state;

  @override
  Future<void> enqueue(Mutation mutation) async {
    if (_isReplay(mutation)) return;

    _outbox[mutation.id] = mutation;
  }

  @override
  Future<void> applyLocal(Mutation mutation) async {
    if (_isReplay(mutation)) return;

    // Everything that can fail is above. From here on nothing throws, so the
    // record and the queue change together or not at all.
    _outbox[mutation.id] = mutation;

    final key = (mutation.entity, mutation.entityId);
    switch (mutation.op) {
      case MutationOp.upsert:
        _records[key] = mutation.payload!;
      case MutationOp.delete:
        _records.remove(key);
    }
  }

  @override
  Future<void> put(
    String entity,
    String entityId,
    Map<String, Object?> payload,
  ) async {
    _records[(entity, entityId)] = freezeJsonMap(payload);
  }

  @override
  Future<void> remove(String entity, String entityId) async {
    _records.remove((entity, entityId));
  }

  @override
  Future<Map<String, Object?>?> recordOf(
    String entity,
    String entityId,
  ) async => _records[(entity, entityId)];

  @override
  Future<Mutation?> mutationOf(String id) async => _outbox[id];

  @override
  Future<List<Mutation>> claimPending({required int limit}) async {
    _requirePositive(limit, 'limit');

    final pending =
        _outbox.values.where((m) => m.status is MutationPending).toList()
          ..sort((a, b) {
            final byHlc = a.hlc.compareTo(b.hlc);
            return byHlc != 0 ? byHlc : a.id.compareTo(b.id);
          });

    final claimed = <Mutation>[];
    for (final mutation in pending.take(limit)) {
      final inFlight = mutation.markInFlight();
      _outbox[mutation.id] = inFlight;
      claimed.add(inFlight);
    }
    return claimed;
  }

  @override
  Future<void> markAcked(List<String> ids) async {
    // Validate everything first, so one bad id leaves the whole batch alone.
    final unique = {...ids};
    for (final id in unique) {
      _requireInFlight(id);
    }
    for (final id in unique) {
      _outbox[id] = _outbox[id]!.markAcked();
    }
  }

  @override
  Future<void> markRejected(String id, String reason) async {
    _outbox[id] = _requireInFlight(id).markRejected(reason);
  }

  @override
  Future<void> markFailed(String id, String error) async {
    _outbox[id] = _requireInFlight(id).markFailed(error);
  }

  @override
  Future<void> requeueOrphans({required int maxAttempts}) async {
    _requirePositive(maxAttempts, 'maxAttempts');

    for (final entry in _outbox.entries.toList()) {
      final status = entry.value.status;
      if (status is! MutationInFlight) continue;

      _outbox[entry.key] = status.attempts + 1 >= maxAttempts
          ? entry.value.markFailed(_interrupted)
          : entry.value.retry();
    }
  }

  @override
  Future<void> requeueFailed({required int maxAttempts}) async {
    _requirePositive(maxAttempts, 'maxAttempts');

    for (final entry in _outbox.entries.toList()) {
      final status = entry.value.status;
      if (status is MutationFailed && status.attempts < maxAttempts) {
        _outbox[entry.key] = entry.value.requeue(keepAttempts: true);
      }
    }
  }

  @override
  Future<SyncState> loadState() async => _state;

  @override
  Future<void> saveState(SyncState state) async {
    if (state.nodeId != _state.nodeId) {
      throw ArgumentError.value(
        state.nodeId,
        'state',
        'Must belong to the node ${_state.nodeId}',
      );
    }

    _state = state;
  }

  static void _requirePositive(int value, String name) {
    if (value <= 0) {
      throw ArgumentError.value(value, name, 'Must be positive');
    }
  }

  /// Whether two mutations carry the same content, ignoring their status.
  ///
  /// The transport form is what the server sees, and it has no status. Once a
  /// mutation was sent, the stored copy is in flight while a replay arrives
  /// pending, so comparing whole mutations would flag a false conflict.
  bool _sameContent(Mutation a, Mutation b) =>
      _equality.equals(a.toJson(), b.toJson());

  /// Checks that [mutation] can be queued, and tells if it was already.
  ///
  /// Returns true for a replay of a mutation already in the queue, with the
  /// same content. Throws if the mutation is not pending or if its id was used
  /// with different content. Changes nothing.
  bool _isReplay(Mutation mutation) {
    if (mutation.status is! MutationPending) {
      throw ArgumentError.value(
        mutation.status,
        'mutation',
        'Must be pending to be queued',
      );
    }

    final existing = _outbox[mutation.id];
    if (existing == null) return false;
    if (_sameContent(existing, mutation)) return true;

    throw StateError(
      'Mutation ${mutation.id} was already applied with different content',
    );
  }

  /// The mutation with this [id], which must exist and be in flight.
  Mutation _requireInFlight(String id) {
    final mutation = _outbox[id];
    if (mutation == null) {
      throw StateError('Mutation $id was never applied');
    }
    if (mutation.status is! MutationInFlight) {
      throw StateError('Mutation $id is not in flight: ${mutation.status}');
    }
    return mutation;
  }
}
