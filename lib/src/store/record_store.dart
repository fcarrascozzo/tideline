import '../hlc/hlc.dart';

/// Where a device keeps the current version of each record.
///
/// It holds plain maps. An app with its own typed database does not need this
/// port: it writes its own rows and only uses the `Outbox`.
///
/// Every write carries the [Hlc] of the change. The store keeps the stamp of
/// the last write it accepted, deletes included, and asks a `ConflictResolver`
/// whether a new write replaces it.
abstract interface class RecordStore {
  /// The current record of [entityId] in [entity], or null if there is none.
  ///
  /// A record that was deleted also reads as null.
  Future<Map<String, Object?>?> recordOf(String entity, String entityId);

  /// The stamp of the last write accepted for [entityId] in [entity].
  ///
  /// A delete counts as a write. Null if the record was never written.
  Future<Hlc?> hlcOf(String entity, String entityId);

  /// Stores [payload] as the current record of [entityId] in [entity].
  ///
  /// Returns true if the write was accepted, and false if the store already
  /// holds a write that wins over [hlc]. A refused write changes nothing.
  ///
  /// The payload is copied in depth and made unmodifiable. Throws an
  /// [ArgumentError] if it holds a value that JSON cannot carry.
  Future<bool> put(
    String entity,
    String entityId,
    Map<String, Object?> payload, {
    required Hlc hlc,
  });

  /// Removes the record of [entityId] in [entity] and keeps a tombstone.
  ///
  /// The tombstone carries [hlc], so an older write that arrives later loses.
  /// It is kept even when there was no record. Returns true if the delete was
  /// accepted, and false if the store already holds a write that wins over it.
  Future<bool> remove(String entity, String entityId, {required Hlc hlc});
}
