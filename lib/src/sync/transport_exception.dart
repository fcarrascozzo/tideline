/// Thrown by a [RemoteTransport] when a whole call failed, for example
/// because the network dropped or the request timed out.
///
/// It is different from a failed [PushResult]: here the server answered
/// nothing about any mutation of the batch.
class TransportException implements Exception {
  /// Creates an exception with a [message] and, optionally, the [cause].
  const TransportException(this.message, {this.cause});

  /// A description of what went wrong
  final String message;

  /// The original error, if there was one
  final Object? cause;

  @override
  String toString() => 'TransportException: $message';
}
