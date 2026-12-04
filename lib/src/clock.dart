/// A source of wall-clock time.
///
/// Abstracted so tests can control time instead of depending on the real system
/// clock.
abstract interface class Clock {
  /// Current time in milliseconds since the Unix epoch.
  int nowMs();
}

/// A [Clock] backed by the system clock.
final class SystemClock implements Clock {
  /// Creates a clock that reads the system time.
  const SystemClock();

  @override
  int nowMs() => DateTime.now().millisecondsSinceEpoch;
}
