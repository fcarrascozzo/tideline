/// Where a device keeps the current version of each record.
///
/// It holds plain maps. An app with its own typed database does not need this
/// port: it writes its own rows and only uses the `Outbox`.
abstract interface class RecordStore {
  /// The current record of [entityId] in [entity], or null if there is none.
  Future<Map<String, Object?>?> recordOf(String entity, String entityId);

  /// Stores [payload] as the current record of [entityId] in [entity]
  ///
  /// The payload is copied in depth and made unmodifiable. Throws an
  /// [ArgumentError] if it holds a value that JSON cannot carry.
  Future<void> put(
    String entity,
    String entityId,
    Map<String, Object?> payload,
  );

  /// Removes the record of [entityId] in [entity]. Does nothing if there is none.
  Future<void> remove(String entity, String entityId);
}
