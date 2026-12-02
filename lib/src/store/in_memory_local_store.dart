import 'package:collection/collection.dart';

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

  /// The current records, by entity name and record id.
  final Map<(String, String), Map<String, Object?>> _records = {};

  /// Every mutation applied, by mutation id.
  final Map<String, Mutation> _outbox = {};

  // ignore: unused_field
  final SyncState _state;

  @override
  Future<void> applyLocal(Mutation mutation) async {
    if (mutation.status is! MutationPending) {
      throw ArgumentError.value(
        mutation.status,
        'mutation',
        'Must be pending to be queued',
      );
    }

    final existing = _outbox[mutation.id];
    if (existing != null) {
      if (_sameContent(existing, mutation)) return;

      throw StateError(
        'Mutation ${mutation.id} was already applied with different content',
      );
    }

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
  Future<Map<String, Object?>?> recordOf(
    String entity,
    String entityId,
  ) async => _records[(entity, entityId)];

  @override
  Future<List<Mutation>> claimPending({required int limit}) =>
      throw UnimplementedError();

  @override
  Future<void> markAcked(List<String> ids) => throw UnimplementedError();

  @override
  Future<void> markRejected(String id, String reason) =>
      throw UnimplementedError();

  @override
  Future<void> markFailed(String id, String error) =>
      throw UnimplementedError();

  @override
  Future<void> requeueOrphans() => throw UnimplementedError();

  @override
  Future<SyncState> loadState() => throw UnimplementedError();

  @override
  Future<void> saveState(SyncState state) => throw UnimplementedError();

  /// Whether two mutations carry the same content, ignoring their status.
  ///
  /// The transport form is what the server sees, and it has no status. Once a
  /// mutation was sent, the stored copy is in flight while a replay arrives
  /// pending, so comparing whole mutations would flag a false conflict.
  bool _sameContent(Mutation a, Mutation b) =>
      _equality.equals(a.toJson(), b.toJson());
}
