import 'dart:math';

/// How long to wait before trying again, given how many sends failed.
///
/// The wait doubles with every failed send, starting at [base], and never
/// goes past [max]. It is pure: it uses no timer and no clock.
class BackoffPolicy {
  /// Creates a policy.
  ///
  /// Throws an [ArgumentError] if [base] is shorter than 1 millisecond or if
  /// [max] is shorter than [base].
  BackoffPolicy({
    this.base = const Duration(seconds: 2),
    this.max = const Duration(minutes: 5),
  }) {
    if (base < const Duration(milliseconds: 1)) {
      throw ArgumentError.value(base, 'base', 'must be at least 1 millisecond');
    }

    if (max < base) {
      throw ArgumentError.value(max, 'max', 'must not be shorter than base');
    }
  }

  /// The wait after the first failed send.
  final Duration base;

  /// The longest wait this policy ever returns.
  final Duration max;

  /// The wait after [attempts] failed sends.
  ///
  /// Returns [Duration.zero] when [attempts] is zero. Throws a [RangeError]
  /// if [attempts] is negative.
  Duration delayFor(int attempts) {
    RangeError.checkNotNegative(attempts, 'attempts');

    if (attempts == 0) return Duration.zero;

    final millis = base.inMilliseconds * pow(2.0, attempts - 1);
    if (millis >= max.inMilliseconds) return max;
    return Duration(milliseconds: millis.round());
  }
}
