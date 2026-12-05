import '../mutation/mutation.dart';
import 'push_result.dart';

/// The only part of Tideline that talks to a server.
///
/// An adapter translates the server's answers into [PushResult] values.
abstract interface class RemoteTransport {
  /// Sends [batch] to the server and returns one result per mutation.
  ///
  /// Throws a `TransportException` if the whole call fails.
  Future<List<PushResult>> push(List<Mutation> batch);
}
