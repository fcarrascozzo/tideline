/// Converts a typed entity of type [T] to and from a plain map.
///
/// The core of Tideline works with `T`. The map form only appears at the edge,
/// in the local store and in the transport, so the payload of a `Mutation` is
/// always built and read through a codec.
abstract interface class EntityCodec<T> {
  /// The entity name, used in every mutation of this type, for example `task`.
  ///
  /// It must follow the entity name rule of `Mutation`: lowercase letters,
  /// digits and underscore, starting with a letter, up to 64 characters.
  String get entity;

  /// The id of the record [value] inside its [entity].
  String idOf(T value);

  /// Converts [value] to a map of JSON-friendly values.
  Map<String, Object?> encode(T value);

  /// Builds an entity from [map], as produced by [encode].
  ///
  /// Throws a [FormatException] if [map] has a missing field or a field of the
  /// wrong type, because the map may come from the network or from storage.
  T decode(Map<String, Object?> map);
}
