import 'package:tideline/src/clock.dart';

/// A [Clock] whose time is set by the test.
final class FakeClock implements Clock {
  FakeClock(this.currentMs);

  /// The time this clock reports, in milliseconds since the Unix epoch.
  int currentMs;

  @override
  int nowMs() => currentMs;
}
