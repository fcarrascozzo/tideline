import 'package:collection/collection.dart';

import '../hlc/hlc.dart';
import '../mutation/json_payload.dart';
import '../mutation/mutation.dart';
import '../mutation/mutation_stage.dart';
import '../mutation/mutation_status.dart';
import '../sync/sync_state.dart';
import 'conflict_resolver.dart';
import 'last_writer_wins.dart';
import 'local_store.dart';

/// A [LocalStore] that keeps everything in memory.
///
/// It is the reference implementation of the contract and is handy for testing
/// an app without a database. Nothing is saved when the process ends.
final class InMemoryLocalStore implements LocalStore {
  /// Creates an empty store for the device [nodeId].
  ///
  /// [_resolver] decides which write wins when two touch the same record. It
  /// keeps the last writer by default.
  InMemoryLocalStore({
    required String nodeId,
    ConflictResolver resolver = const LastWriterWins(),
  }) : _resolver = resolver,
       _state = SyncState.initial(nodeId: nodeId);

  static const DeepCollectionEquality _equality = DeepCollectionEquality();

  /// The error recorded when a crash interrupts a send that hit the limit.
  static const String _interrupted = 'Interrupted before the server answered';

  /// Orders mutations by timestamp, and by id when the timestamps tie.
  static int _oldestFirst(Mutation a, Mutation b) {
    final byHlc = a.hlc.compareTo(b.hlc);
    return byHlc != 0 ? byHlc : a.id.compareTo(b.id);
  }

  /// Every mutation applied, by mutation id.
  final Map<String, Mutation> _outbox = {};

  /// The saved sync state. Starts as the initial state of this device.
  SyncState _state;

  final ConflictResolver _resolver;

  /// The last accepted write of each record, by entity name and record id.
  ///
  /// A null payload is a tombstone.
  final Map<(String, String), ({Map<String, Object?>? payload, Hlc hlc})>
  _entries = {};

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

    final payload = switch (mutation.op) {
      MutationOp.upsert => mutation.payload!,
      MutationOp.delete => null,
    };
    _write(mutation.entity, mutation.entityId, payload, mutation.hlc);
  }

  @override
  Future<bool> put(
    String entity,
    String entityId,
    Map<String, Object?> payload, {
    required Hlc hlc,
  }) async => _write(entity, entityId, freezeJsonMap(payload), hlc);

  @override
  Future<bool> remove(
    String entity,
    String entityId, {
    required Hlc hlc,
  }) async => _write(entity, entityId, null, hlc);

  @override
  Future<Map<String, Object?>?> recordOf(
    String entity,
    String entityId,
  ) async => _entries[(entity, entityId)]?.payload;

  @override
  Future<Hlc?> hlcOf(String entity, String entityId) async =>
      _entries[(entity, entityId)]?.hlc;

  /// Stores the write if the resolver accepts it. A null [payload] is a delete.
  bool _write(
    String entity,
    String entityId,
    Map<String, Object?>? payload,
    Hlc hlc,
  ) {
    final key = (entity, entityId);

    if (!_resolver.incomingWins(current: _entries[key]?.hlc, incoming: hlc)) {
      return false;
    }

    _entries[key] = (payload: payload, hlc: hlc);
    return true;
  }

  @override
  Future<Mutation?> mutationOf(String id) async => _outbox[id];

  @override
  Future<List<Mutation>> mutationsIn(Set<MutationStage> stages) async =>
      _outbox.values.where((m) => stages.contains(m.stage)).toList()
        ..sort(_oldestFirst);

  @override
  Future<Map<MutationStage, int>> counts() async {
    final counts = {for (final stage in MutationStage.values) stage: 0};

    for (final mutation in _outbox.values) {
      counts[mutation.stage] = counts[mutation.stage]! + 1;
    }

    return Map.unmodifiable(counts);
  }

  @override
  Future<List<Mutation>> claimPending({required int limit}) async {
    _requirePositive(limit, 'limit');

    final pending =
        _outbox.values.where((m) => m.status is MutationPending).toList()
          ..sort(_oldestFirst);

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
  Future<void> requeue(String id) async {
    _outbox[id] = _requireFailed(id).requeue();
  }

  @override
  Future<int> purgeAcked() async {
    final before = _outbox.length;
    _outbox.removeWhere((_, mutation) => mutation.status is MutationAcked);
    return before - _outbox.length;
  }

  @override
  Future<void> discard(String id) async {
    final mutation = _outbox[id];
    if (mutation == null) {
      throw StateError('Mutation $id was never applied');
    }

    final status = mutation.status;
    if (status is! MutationRejected && status is! MutationFailed) {
      throw StateError('Mutation $id cannot be discarded: $status');
    }

    _outbox.remove(id);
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

  /// The mutation with this [id], which must be failed.
  Mutation _requireFailed(String id) {
    final mutation = _outbox[id];
    if (mutation == null) {
      throw StateError('Mutation $id was never applied');
    }
    if (mutation.status is! MutationFailed) {
      throw StateError('Mutation $id is not failed: ${mutation.status}');
    }
    return mutation;
  }
}
