import '../mutation/mutation.dart';
import 'pull_result.dart';
import 'push_result.dart';

/// The only part of Tideline that talks to a server.
///
/// An adapter translates the server's answers into [PushResult] and
/// [PullResult] values.
abstract interface class RemoteTransport {
  /// Sends [batch] to the server and returns one result per mutation.
  ///
  /// Throws a `TransportException` if the whole call fails.
  Future<List<PushResult>> push(List<Mutation> batch);

  /// Fetches up to [limit] changes that happened on the server after
  /// [cursor]. A null [cursor] means from the beginning.
  ///
  /// Throws a `TransportException` if the call fails.
  Future<PullResult> pull({String? cursor, required int limit});
}
