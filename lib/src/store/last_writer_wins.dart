import '../hlc/hlc.dart';
import 'conflict_resolver.dart';

/// Keeps the write with the greatest [Hlc].
///
/// A write with the same [Hlc] as the stored one does not win. It is the same
/// write coming back, so ignoring it keeps replays harmless.
final class LastWriterWins implements ConflictResolver {
  /// Creates the resolver. It holds no state.
  const LastWriterWins();

  @override
  bool incomingWins({required Hlc? current, required Hlc incoming}) =>
      current == null || incoming.compareTo(current) > 0;
}
