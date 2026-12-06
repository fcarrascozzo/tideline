import '../mutation/mutation.dart';
import '../mutation/mutation_stage.dart';
import '../sync/sync_state.dart';

/// The queue of local changes waiting to be sent, plus the sync state.
///
/// It knows nothing about records. An app with its own database calls
/// [enqueue] inside the same transaction that writes its data, which is the
/// transactional outbox pattern.
abstract interface class Outbox {
  /// Queues [mutation] as pending.
  ///
  /// Enqueuing a mutation whose id was already queued, with the same content,
  /// does nothing. Throws a [StateError] if the id was queued with different
  /// content, and an [ArgumentError] if [mutation] is not pending.
  Future<void> enqueue(Mutation mutation);

  /// The mutation with this [id] as the store holds it now, or null if the id
  /// was never queued.
  Future<Mutation?> mutationOf(String id);

  /// The mutations whose stage is in [stages], oldest first.
  ///
  /// The order is the timestamp of the mutation, and the id breaks a tie, the
  /// same order [claimPending] uses. An empty set gives an empty list. The
  /// list is a copy, so changing it does not change the store.
  Future<List<Mutation>> mutationsIn(Set<MutationStage> stages);

  /// How many mutations the store holds in each stage.
  ///
  /// Every stage is in the map, with zero when there is none. The map cannot
  /// be changed.
  Future<Map<MutationStage, int>> counts();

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

  /// Recovers every in-flight mutation, counting each one as a failed send.
  ///
  /// A mutation that reaches [maxAttempts] failed sends becomes failed. The
  /// others go back in the queue. Meant for startup, to recover what a crash
  /// left in flight.
  ///
  /// Throws an [ArgumentError] if [maxAttempts] is not positive.
  Future<void> requeueOrphans({required int maxAttempts});

  /// Puts failed mutations back in the queue, keeping their attempts.
  ///
  /// Only mutations that failed fewer than [maxAttempts] times come back. The
  /// others stay failed until the app requeues them with [requeue] or drops
  /// them with [discard].
  ///
  /// Throws an [ArgumentError] if [maxAttempts] is not positive.
  Future<void> requeueFailed({required int maxAttempts});

  /// Puts the failed mutation with this [id] back in the queue, as a new
  /// start: its attempts go back to zero.
  ///
  /// It is the way out for a mutation that reached the attempt limit, which
  /// [requeueFailed] leaves alone. A rejected mutation cannot come back,
  /// because the server refused it for good. Drop it with [discard].
  ///
  /// Throws a [StateError] if the id is unknown or the mutation is not failed.
  /// Nothing changes in that case.
  Future<void> requeue(String id);

  /// Removes every acknowledged mutation and returns how many it removed.
  ///
  /// The server already has them, so nothing is lost. Afterwards [mutationOf]
  /// gives null for those ids, and [counts] shows zero acked. Queuing one of
  /// those ids again is not seen as a replay, but the server ignores it
  /// because the id is an idempotency key.
  Future<int> purgeAcked();

  /// Removes the rejected or failed mutation with this [id] from the queue.
  ///
  /// It does not touch the record: the local write stays as it is. Only a
  /// mutation that is stuck can be discarded. A pending or in-flight one may
  /// still reach the server, and an acked one goes away with [purgeAcked].
  ///
  /// Throws a [StateError] if the id is unknown or the mutation is not
  /// rejected or failed. Nothing changes in that case.
  Future<void> discard(String id);

  /// Reads the saved sync state, or the initial state if none was saved.
  Future<SyncState> loadState();

  /// Saves [state] as the current sync state.
  ///
  /// Throws an [ArgumentError] if [state] belongs to another node.
  Future<void> saveState(SyncState state);
}
