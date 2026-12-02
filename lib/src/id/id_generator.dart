/// Creates the unique ids of new mutations.
abstract interface class IdGenerator {
  /// Returns a new id. Every call returns a different value.
  String next();
}
