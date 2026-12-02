/// The deepest nesting a payload may have, counting the top-level map.
const int _maxDepth = 100;

/// Copies [source] into a deeply unmodifiable map, checking that every value
/// can travel as JSON.
///
/// A value is valid if it is null, a [bool], a finite [num], a [String], a
/// [List] of valid values or a [Map] with [String] keys and valid values.
/// Anything else, such as a [DateTime], a [Uri] or a [Set], must be converted
/// by the caller first, which is the job of an `EntityCodec`.
///
/// Throws an [ArgumentError] that says where the invalid value is, for example
/// `cargas[1].data`. Nesting deeper than 100 levels is also refused, which
/// stops structures that point back to themselves.
Map<String, Object?> freezeJsonMap(Map<String, Object?> source) =>
    _freezeMap(source, '', 1);

Map<String, Object?> _freezeMap(
  Map<Object?, Object?> source,
  String path,
  int depth,
) {
  _checkDepth(depth, path);

  final frozen = <String, Object?>{};
  for (final MapEntry(:key, :value) in source.entries) {
    if (key is! String) {
      throw _invalid(key, path, 'a map key must be a String');
    }

    frozen[key] = _freeze(value, path.isEmpty ? key : '$path.$key', depth + 1);
  }

  return Map.unmodifiable(frozen);
}

List<Object?> _freezeList(List<Object?> source, String path, int depth) {
  _checkDepth(depth, path);

  return List.unmodifiable([
    for (var i = 0; i < source.length; i++)
      _freeze(source[i], '$path[$i]', depth + 1),
  ]);
}

Object? _freeze(Object? value, String path, int depth) => switch (value) {
  null || bool() || String() => value,
  final num number when number.isFinite => number,
  final Map<Object?, Object?> map => _freezeMap(map, path, depth),
  final List<Object?> list => _freezeList(list, path, depth),
  _ => throw _invalid(value, path, 'a value JSON cannot carry'),
};

void _checkDepth(int depth, String path) {
  if (depth > _maxDepth) {
    throw ArgumentError(
      'payload is nested more than $_maxDepth levels, at $path',
    );
  }
}

ArgumentError _invalid(Object? value, String path, String problem) =>
    ArgumentError.value(
      value,
      'payload',
      '$problem, at ${path.isEmpty ? 'the root' : path}',
    );
