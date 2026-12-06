import 'pull_report.dart';
import 'push_report.dart';

/// What one full pass did: the push first, then the pull.
final class SyncReport {
  /// Creates a report from the two halves of a pass.
  const SyncReport({required this.push, required this.pull});

  /// What the push half did.
  final PushReport push;

  /// What the pull half did.
  final PullReport pull;

  /// How long the app should wait before the next pass.
  ///
  /// It comes from the push: zero when nothing failed.
  Duration get retryAfter => push.retryAfter;

  /// Whether the outbox still holds pending mutations after the push.
  ///
  /// It comes from the push.
  bool get hasMorePending => push.hasMorePending;

  @override
  bool operator ==(Object other) =>
      other is SyncReport && other.push == push && other.pull == pull;

  @override
  int get hashCode => Object.hash(push, pull);

  @override
  String toString() => 'SyncReport(push: $push, pull: $pull)';
}
