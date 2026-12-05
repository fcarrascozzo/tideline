/// What one push pass did.
final class PushReport {
  /// Creates a report. Everything defaults to "nothing happened".
  const PushReport({
    this.accepted = 0,
    this.rejected = 0,
    this.failed = 0,
    this.retryAfter = Duration.zero,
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

  @override
  bool operator ==(Object other) =>
      other is PushReport &&
      other.accepted == accepted &&
      other.rejected == rejected &&
      other.failed == failed &&
      other.retryAfter == retryAfter;

  @override
  int get hashCode => Object.hash(accepted, rejected, failed, retryAfter);

  @override
  String toString() =>
      'PushReport(accepted: $accepted, rejected: $rejected, '
      'failed: $failed, retryAfter: $retryAfter)';
}
