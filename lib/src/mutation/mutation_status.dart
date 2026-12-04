/// The lifecycle state of a [Mutation] in the outbox.
///
/// A sealed hierarchy: each state carries only the data that makes sense for
/// it, so illegal combinations (a rejected mutation with attempts, a pending
/// one with a reason) cannot be built.
sealed class MutationStatus {
  /// Base constructor for the states.
  const MutationStatus();
}

/// Waiting in the outbox to be sent.
final class MutationPending extends MutationStatus {
  /// Creates a pending state after [attempts] previous sends.
  ///
  /// Throws a [RangeError] if [attempts] is negative.
  MutationPending(this.attempts) {
    RangeError.checkNotNegative(attempts, 'attempts');
  }

  /// How many sends already ended without success.
  final int attempts;

  @override
  bool operator ==(Object other) =>
      other is MutationPending && other.attempts == attempts;

  @override
  int get hashCode => Object.hash(MutationPending, attempts);
}

/// Sent to the server, waiting for the answer.
final class MutationInFlight extends MutationStatus {
  /// Creates an in-flight state after [attempts] previous sends.
  ///
  /// Throws a [RangeError] if [attempts] is negative.
  MutationInFlight(this.attempts) {
    RangeError.checkNotNegative(attempts, 'attempts');
  }

  /// How many sends ended without success before the current one.
  final int attempts;

  @override
  bool operator ==(Object other) =>
      other is MutationInFlight && other.attempts == attempts;

  @override
  int get hashCode => Object.hash(MutationInFlight, attempts);
}

/// Accepted by the server. Terminal state.
final class MutationAcked extends MutationStatus {
  /// Creates the acknowledged state.
  const MutationAcked();

  @override
  bool operator ==(Object other) => other is MutationAcked;

  @override
  int get hashCode => (MutationAcked).hashCode;
}

/// Permanently refused by the server. Terminal state.
final class MutationRejected extends MutationStatus {
  /// Creates a rejected state with the server's [reason].
  ///
  /// Throws an [ArgumentError] if [reason] is empty.
  MutationRejected(this.reason) {
    if (reason.isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'must not be empty');
    }
  }

  /// Why the server refused the mutation.
  final String reason;

  @override
  bool operator ==(Object other) =>
      other is MutationRejected && other.reason == reason;

  @override
  int get hashCode => Object.hash(MutationRejected, reason);
}

/// Technical failure while sending. It may go back to the queue.
final class MutationFailed extends MutationStatus {
  /// Creates a failed state after [attempts] unsuccessful sends, with the
  /// [error] text.
  ///
  /// Throws a [RangeError] if [attempts] is negative and an [ArgumentError]
  /// if [error] is empty.
  MutationFailed(this.attempts, this.error) {
    RangeError.checkNotNegative(attempts, 'attempts');
    if (error.isEmpty) {
      throw ArgumentError.value(error, 'error', 'must not be empty');
    }
  }

  /// How many sends ended without success, counting the one that failed.
  final int attempts;

  /// A description of the failure.
  final String error;

  @override
  bool operator ==(Object other) =>
      other is MutationFailed &&
      other.attempts == attempts &&
      other.error == error;

  @override
  int get hashCode => Object.hash(MutationFailed, attempts, error);
}
