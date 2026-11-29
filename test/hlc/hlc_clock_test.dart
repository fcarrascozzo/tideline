import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/hlc/hlc_clock.dart';
import 'package:tideline/src/hlc/hlc_exception.dart';

import '../support/fake_clock.dart';

void main() {
  group('HlcClock.send', () {
    late FakeClock clock;
    late HlcClock hlcClock;

    setUp(() {
      clock = FakeClock(1000);
      hlcClock = HlcClock(nodeId: 'a', clock: clock);
    });

    test('uses the wall clock and resets the counter when time advances', () {
      expect(hlcClock.send(), Hlc(physicalMs: 1000, counter: 0, nodeId: 'a'));

      clock.currentMs = 1005;

      expect(hlcClock.send(), Hlc(physicalMs: 1005, counter: 0, nodeId: 'a'));
    });

    test('increments the counter when the wall clock does not advance', () {
      expect(hlcClock.send(), Hlc(physicalMs: 1000, counter: 0, nodeId: 'a'));
      expect(hlcClock.send(), Hlc(physicalMs: 1000, counter: 1, nodeId: 'a'));
      expect(hlcClock.send(), Hlc(physicalMs: 1000, counter: 2, nodeId: 'a'));
    });

    test('never goes backwards when the wall clock goes back', () {
      expect(hlcClock.send(), Hlc(physicalMs: 1000, counter: 0, nodeId: 'a'));

      clock.currentMs = 900;

      expect(hlcClock.send(), Hlc(physicalMs: 1000, counter: 1, nodeId: 'a'));
    });

    test('every timestamp is greater than the previous one', () {
      var previous = hlcClock.send();

      for (final reading in [1000, 1000, 900, 1100, 1100, 50, 1200]) {
        clock.currentMs = reading;
        final next = hlcClock.send();

        expect(next.compareTo(previous), isPositive);
        previous = next;
      }
    });

    test('throws when the counter would exceed its maximum', () {
      // The clock is frozen, so every send increments the counter.
      for (var i = 0; i <= Hlc.maxCounter; i++) {
        hlcClock.send();
      }

      expect(
        () => hlcClock.send(),
        throwsA(isA<HlcCounterOverflowException>()),
      );
    });

    test('recovers once the wall clock advances after an overflow', () {
      for (var i = 0; i <= Hlc.maxCounter; i++) {
        hlcClock.send();
      }
      expect(() => hlcClock.send(), throwsA(isA<HlcException>()));

      clock.currentMs = 2000;

      expect(hlcClock.send(), Hlc(physicalMs: 2000, counter: 0, nodeId: 'a'));
    });
  });
}
