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

  group('HlcClock.receive', () {
    late FakeClock clock;
    late HlcClock hlcClock;

    setUp(() {
      clock = FakeClock(1000);
      hlcClock = HlcClock(nodeId: 'a', clock: clock);
    });

    test('uses the wall clock when it is ahead of everything seen', () {
      final result = hlcClock.receive(remoteAt(500, 7));

      expect(result, Hlc(physicalMs: 1000, counter: 0, nodeId: 'a'));
    });

    test('follows the remote counter when only the remote is ahead', () {
      final result = hlcClock.receive(remoteAt(1010, 4));

      expect(result, Hlc(physicalMs: 1010, counter: 5, nodeId: 'a'));
    });

    test('follows the local counter when only the local one is ahead', () {
      hlcClock.send(); // (1000, 0)
      clock.currentMs = 900;

      final result = hlcClock.receive(remoteAt(800, 9));

      expect(result, Hlc(physicalMs: 1000, counter: 1, nodeId: 'a'));
    });

    test('takes the larger counter plus one on a tie (remote larger)', () {
      hlcClock.send(); // (1000, 0)
      clock.currentMs = 900;

      final result = hlcClock.receive(remoteAt(1000, 5));

      expect(result, Hlc(physicalMs: 1000, counter: 6, nodeId: 'a'));
    });

    test('takes the larger counter plus one on a tie (local larger)', () {
      hlcClock
        ..send() // (1000, 0)
        ..send() // (1000, 1)
        ..send(); // (1000, 2)
      clock.currentMs = 900;

      final result = hlcClock.receive(remoteAt(1000, 1));

      expect(result, Hlc(physicalMs: 1000, counter: 3, nodeId: 'a'));
    });

    test('is always greater than the previous and the remote timestamp', () {
      var previous = hlcClock.send();

      for (final (now, remoteMs, remoteCounter) in [
        (1000, 900, 3),
        (1000, 1000, 9),
        (1010, 1005, 0),
        (900, 1000, 4),
        (1010, 1010, 50),
        (50, 2000, 0),
      ]) {
        clock.currentMs = now;
        final remote = remoteAt(remoteMs, remoteCounter);
        final next = hlcClock.receive(remote);

        expect(next.compareTo(previous), isPositive);
        expect(next.compareTo(remote), isPositive);
        previous = next;
      }
    });

    test('rejects a remote timestamp too far ahead of the wall clock', () {
      // The default limit is one minute (60000 ms).
      expect(
        () => hlcClock.receive(remoteAt(1000 + 60001, 0)),
        throwsA(isA<HlcDriftException>()),
      );
    });

    test('accepts a remote timestamp exactly at the drift limit', () {
      final result = hlcClock.receive(remoteAt(1000 + 60000, 0));

      expect(result, Hlc(physicalMs: 61000, counter: 1, nodeId: 'a'));
    });

    test('respects a custom drift limit', () {
      final strict = HlcClock(
        nodeId: 'a',
        clock: clock,
        maxDrift: const Duration(seconds: 5),
      );

      expect(
        () => strict.receive(remoteAt(1000 + 5001, 0)),
        throwsA(isA<HlcDriftException>()),
      );
      expect(
        strict.receive(remoteAt(1000 + 5000, 0)),
        Hlc(physicalMs: 6000, counter: 1, nodeId: 'a'),
      );
    });

    test('keeps its state when a remote timestamp is rejected', () {
      expect(hlcClock.send(), Hlc(physicalMs: 1000, counter: 0, nodeId: 'a'));

      expect(
        () => hlcClock.receive(remoteAt(1000 + 60001, 0)),
        throwsA(isA<HlcDriftException>()),
      );

      expect(hlcClock.send(), Hlc(physicalMs: 1000, counter: 1, nodeId: 'a'));
    });

    test('throws on counter overflow and keeps its state', () {
      expect(
        () => hlcClock.receive(remoteAt(1000, Hlc.maxCounter)),
        throwsA(isA<HlcCounterOverflowException>()),
      );

      expect(hlcClock.send(), Hlc(physicalMs: 1000, counter: 0, nodeId: 'a'));
    });

    test('absorbs a timestamp that carries its own nodeId', () {
      hlcClock.send(); // (1000, 0)
      clock.currentMs = 900;

      final result = hlcClock.receive(
        Hlc(physicalMs: 1000, counter: 5, nodeId: 'a'),
      );

      expect(result, Hlc(physicalMs: 1000, counter: 6, nodeId: 'a'));
    });
  });

  group('HlcClock initial state', () {
    test('starts at zero when nothing was persisted', () {
      final hlcClock = HlcClock(nodeId: 'a', clock: FakeClock(1000));

      expect(hlcClock.last, Hlc(physicalMs: 0, counter: 0, nodeId: 'a'));
    });

    test(
      'resumes after a persisted timestamp when the wall clock is behind',
      () {
        final hlcClock = HlcClock(
          nodeId: 'a',
          clock: FakeClock(500),
          lastSeen: Hlc(physicalMs: 5000, counter: 3, nodeId: 'a'),
        );

        expect(hlcClock.send(), Hlc(physicalMs: 5000, counter: 4, nodeId: 'a'));
      },
    );

    test('uses the wall clock when it is ahead of the persisted timestamp', () {
      final hlcClock = HlcClock(
        nodeId: 'a',
        clock: FakeClock(1000),
        lastSeen: Hlc(physicalMs: 800, counter: 9, nodeId: 'a'),
      );

      expect(hlcClock.send(), Hlc(physicalMs: 1000, counter: 0, nodeId: 'a'));
    });

    test('accepts a timestamp from another node but keeps its own nodeId', () {
      final hlcClock = HlcClock(
        nodeId: 'a',
        clock: FakeClock(500),
        lastSeen: Hlc(physicalMs: 5000, counter: 3, nodeId: 'b'),
      );

      expect(hlcClock.send(), Hlc(physicalMs: 5000, counter: 4, nodeId: 'a'));
    });

    test('last reflects the latest send and receive', () {
      final clock = FakeClock(1000);
      final hlcClock = HlcClock(nodeId: 'a', clock: clock);

      final sent = hlcClock.send();
      expect(hlcClock.last, sent);

      clock.currentMs = 1010;
      final received = hlcClock.receive(remoteAt(1005, 2));
      expect(hlcClock.last, received);
    });

    test('rejects a negative maxDrift', () {
      expect(
        () => HlcClock(
          nodeId: 'a',
          clock: FakeClock(1000),
          maxDrift: const Duration(seconds: -1),
        ),
        throwsArgumentError,
      );
    });

    test('accepts a zero maxDrift', () {
      final hlcClock = HlcClock(
        nodeId: 'a',
        clock: FakeClock(1000),
        maxDrift: Duration.zero,
      );

      expect(
        () => hlcClock.receive(remoteAt(1001, 0)),
        throwsA(isA<HlcDriftException>()),
      );
      expect(
        hlcClock.receive(remoteAt(1000, 0)),
        Hlc(physicalMs: 1000, counter: 1, nodeId: 'a'),
      );
    });
  });
}

Hlc remoteAt(int physicalMs, int counter) =>
    Hlc(physicalMs: physicalMs, counter: counter, nodeId: 'b');
