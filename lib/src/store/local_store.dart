import '../mutation/mutation.dart';
import '../sync/sync_state.dart';

/// Where a device keeps its records, its outbox and its sync state.
///
/// It works with [Mutation]s and plain maps. Converting to and from typed
/// entities is done above it, with an `EntityCodec`.
abstract interface class LocalStore {
  /// Saves the change and queues [mutation] as one atomic operation.
  ///
  /// An upsert stores the payload as the current record, and a delete removes
  /// the record. If anything fails, neither the record nor the queue changes.
  ///
  /// Applying a mutation whose id was already applied, with the same content,
  /// does nothing. Throws a [StateError] if the id was applied with different
  /// content, and an [ArgumentError] if [mutation] is not pending.
  Future<void> applyLocal(Mutation mutation);

  /// The current record of [entityId] in [entity], or null if the is none.
  Future<Map<String, Object?>?> recordOf(String entity, String entityId);

  /// The mutation with this [id] as the store holds it now, or null if the id
  /// was never applied.
  Future<Mutation?> mutationOf(String id);

  /// Takes up to [limit] pending mutations, oldest first, and marks them in
  /// flight so no other sync cycle sends them again.
  Future<List<Mutation>> claimPending({required int limit});

  /// Records that the server accepted the mutations with these [ids].
  ///
  /// Throws a [StateError] if an id is unknown or not in flight. Nothing
  /// changes in that case.
  Future<void> markAcked(List<String> ids);

  /// Records that the server permanently refused the mutation with this [id].
  ///
  /// Throws a [StateError] if it is unknown or not in flight.
  Future<void> markRejected(String id, String reason);

  /// Records a technical failure while sending the mutation with this [id].
  ///
  /// Throws a [StateError] if it is unknown or not in flight.
  Future<void> markFailed(String id, String error);

  /// Puts back in the queue every in-flight mutation, adding one attempt.
  ///
  /// Meant for startup, to recover what a crash left in flight.
  Future<void> requeueOrphans();

  /// Reads the saved sync state, or the initial state if none was saved.
  Future<SyncState> loadState();

  /// Saves [state] as the current sync state.
  Future<void> saveState(SyncState state);
}
