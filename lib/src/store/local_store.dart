import '../mutation/mutation.dart';
import 'outbox.dart';
import 'record_store.dart';

/// An [Outbox] and a [RecordStore] that can change together.
///
/// It is the shortcut for an app with no database of its own, such as the
/// in-memory store. An app with typed tables implements only the [Outbox].
abstract interface class LocalStore implements Outbox, RecordStore {
  /// Saves the change and queues [mutation] as one atomic operation.
  ///
  /// An upsert stores the payload as the current record, and a delete removes
  /// the record and keeps a tombstone. The record changes only if the
  /// mutation wins over the last write, by the [Hlc]. The mutation is queued
  /// either way, because the server must still hear about it. If anything
  /// fails, neither the record nor the queue changes.
  ///
  /// Applying a mutation whose id was already applied, with the same content,
  /// does nothing. Throws a [StateError] if the id was applied with different
  /// content, and an [ArgumentError] if [mutation] is not pending.
  Future<void> applyLocal(Mutation mutation);
}
