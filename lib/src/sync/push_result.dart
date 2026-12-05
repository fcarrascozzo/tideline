/// What the server answered about one pushed mutation.
sealed class PushResult {
  const PushResult(this.mutationId);

  /// The id of the mutation this result is about.
  final String mutationId;
}

/// The server accepted the mutation.
///
/// A mutation the server had already processed also counts as accepted,
/// because the mutation id is an idempotency key.
final class PushAccepted extends PushResult {
  /// Creates the result for the mutation with this [mutationId].
  const PushAccepted(super.mutationId);

  @override
  bool operator ==(Object other) =>
      other is PushAccepted && other.mutationId == mutationId;

  @override
  int get hashCode => Object.hash(PushAccepted, mutationId);

  @override
  String toString() => 'PushAccepted($mutationId)';
}

/// The server refused the mutation for good.
final class PushRejected extends PushResult {
  /// Creates the result for the mutation with this [mutationId], refused for
  /// this [reason].
  const PushRejected(super.mutationId, this.reason);

  /// Why the server refused it.
  final String reason;

  @override
  bool operator ==(Object other) =>
      other is PushRejected &&
      other.mutationId == mutationId &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(PushRejected, mutationId, reason);

  @override
  String toString() => 'PushRejected($mutationId, $reason)';
}

/// A technical failure while handling this mutation. It can be tried again.
final class PushFailed extends PushResult {
  /// Creates the result for the mutation with this [mutationId], which failed
  /// with this [error].
  const PushFailed(super.mutationId, this.error);

  /// A description of what went wrong.
  final String error;

  @override
  bool operator ==(Object other) =>
      other is PushFailed &&
      other.mutationId == mutationId &&
      other.error == error;

  @override
  int get hashCode => Object.hash(PushFailed, mutationId, error);

  @override
  String toString() => 'PushFailed($mutationId, $error)';
}
