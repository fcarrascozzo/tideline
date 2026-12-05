import 'remote_change.dart';

/// One page of changes the server sent in answer to a pull.
final class PullResult {
  /// Creates a page.
  ///
  /// The [changes] are copied into an unmodifiable list. Throws an
  /// [ArgumentError] if [nextCursor] is empty.
  PullResult({
    required List<RemoteChange> changes,
    required this.nextCursor,
    this.hasMore = false,
  }) : changes = List.unmodifiable(changes) {
    if (nextCursor.isEmpty) {
      throw ArgumentError.value(nextCursor, 'nextCursor', 'must not be empty');
    }
  }

  /// The changes of this page, oldest first. Unmodifiable.
  final List<RemoteChange> changes;

  /// Where the next pull starts. Opaque to the client.
  ///
  /// When there are no changes, the server still answers with a cursor.
  final String nextCursor;

  /// Whether the server has more changes after this page.
  final bool hasMore;
}
