import 'package:collection/collection.dart';

import 'push_result.dart';

/// What one push pass did.
final class PushReport {
  /// Creates a report. Everything defaults to "nothing happened".
  const PushReport({
    this.accepted = 0,
    this.rejections = const [],
    this.failed = 0,
    this.retryAfter = Duration.zero,
    this.hasMorePending = false,
  });

  /// How many mutations the server accepted.
  final int accepted;

  /// The mutations the server refused for good in this pass, with the reason
  /// for each, in the order they were sent.
  ///
  /// The records written by these mutations stay as they are: Tideline does not
  /// roll them back. The app decides what to do, for example telling the user
  /// or writing a corrected value as a new mutation.
  final List<PushRejected> rejections;

  /// How many mutations the server refused for good.
  int get rejected => rejections.length;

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
      const ListEquality<PushRejected>().equals(other.rejections, rejections) &&
      other.failed == failed &&
      other.retryAfter == retryAfter &&
      other.hasMorePending == hasMorePending;

  @override
  int get hashCode => Object.hash(
    accepted,
    Object.hashAll(rejections),
    failed,
    retryAfter,
    hasMorePending,
  );

  @override
  String toString() =>
      'PushReport(accepted: $accepted, rejections: $rejections, '
      'failed: $failed, retryAfter: $retryAfter, '
      'hasMorePending: $hasMorePending)';
}
