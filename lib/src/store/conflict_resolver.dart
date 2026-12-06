import '../hlc/hlc.dart';

/// Decides which of two writes to the same record wins.
///
/// The store asks it every time a write arrives, whether the write is local
/// or comes from the server.
abstract interface class ConflictResolver {
  /// Whether a write stamped [incoming] replaces the stored write stamped
  /// [current].
  ///
  /// [current] is null when the record was never written.
  bool incomingWins({required Hlc? current, required Hlc incoming});
}
