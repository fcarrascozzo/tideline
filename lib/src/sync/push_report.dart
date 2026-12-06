/// What one push pass did.
final class PushReport {
  /// Creates a report. Everything defaults to "nothing happened".
  const PushReport({
    this.accepted = 0,
    this.rejected = 0,
    this.failed = 0,
    this.retryAfter = Duration.zero,
    this.hasMorePending = false,
  });

  /// How many mutations the server accepted.
  final int accepted;

  /// How many mutations the server refused for good.
  final int rejected;

  /// How many mutations failed and may be tried again.
  final int failed;

  /// How long the app should wait before the next pass.
  ///
  /// Zero when nothing failed.
  final Duration retryAfter;

  /// Whether the outbox still holds pending mutations after this pass.
  ///
  /// When true, call the engine again right away. Mutations that failed in
  /// this pass are not pending: they come back at the start of the next pass,
  /// and [retryAfter] says when to call.
  final bool hasMorePending;

  @override
  bool operator ==(Object other) =>
      other is PushReport &&
      other.accepted == accepted &&
      other.rejected == rejected &&
      other.failed == failed &&
      other.retryAfter == retryAfter &&
      other.hasMorePending == hasMorePending;

  @override
  int get hashCode =>
      Object.hash(accepted, rejected, failed, retryAfter, hasMorePending);

  @override
  String toString() =>
      'PushReport(accepted: $accepted, rejected: $rejected, '
      'failed: $failed, retryAfter: $retryAfter, '
      'hasMorePending: $hasMorePending)';
}
