import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';

void main() {
  group('Hlc.compareTo', () {
    test('orders by physicalMs first', () {
      final earlier = Hlc(physicalMs: 1000, counter: 5, nodeId: 'b');
      final later = Hlc(physicalMs: 2000, counter: 0, nodeId: 'a');

      expect(earlier.compareTo(later), isNegative);
      expect(later.compareTo(earlier), isPositive);
    });

    test('uses counter when physicalMs ties', () {
      final low = Hlc(physicalMs: 1000, counter: 1, nodeId: 'b');
      final high = Hlc(physicalMs: 1000, counter: 2, nodeId: 'a');

      expect(low.compareTo(high), isNegative);
      expect(high.compareTo(low), isPositive);
    });

    test('uses nodeId when physicalMs and counter tie', () {
      final a = Hlc(physicalMs: 1000, counter: 1, nodeId: 'a');
      final b = Hlc(physicalMs: 1000, counter: 1, nodeId: 'b');

      expect(a.compareTo(b), isNegative);
      expect(b.compareTo(a), isPositive);
    });

    test('is zero for identical values', () {
      final a = Hlc(physicalMs: 1000, counter: 1, nodeId: 'a');
      final b = Hlc(physicalMs: 1000, counter: 1, nodeId: 'a');

      expect(a.compareTo(b), isZero);
    });
  });

  group('Hlc equality', () {
    test('is equal when all fields match', () {
      final a = Hlc(physicalMs: 1000, counter: 1, nodeId: 'a');
      final b = Hlc(physicalMs: 1000, counter: 1, nodeId: 'a');

      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
    });

    test('is different when any field differs', () {
      final base = Hlc(physicalMs: 1000, counter: 1, nodeId: 'a');

      expect(base, isNot(Hlc(physicalMs: 1001, counter: 1, nodeId: 'a')));
      expect(base, isNot(Hlc(physicalMs: 1000, counter: 2, nodeId: 'a')));
      expect(base, isNot(Hlc(physicalMs: 1000, counter: 1, nodeId: 'b')));
    });
  });

  group('Hlc validation', () {
    test('rejects physicalMs outside 0..maxPhysicalMs', () {
      expect(() => Hlc(physicalMs: -1, counter: 0, nodeId: 'a'), throwsRangeError);
      expect(() => Hlc(physicalMs: Hlc.maxPhysicalMs + 1, counter: 0, nodeId: 'a'), throwsRangeError);
    });

    test('accepts physicalMs boundaries', () {
      expect(Hlc(physicalMs: 0, counter: 0, nodeId: 'a').physicalMs, 0);

      expect(Hlc(physicalMs: Hlc.maxPhysicalMs, counter: 0, nodeId: 'a').physicalMs, Hlc.maxPhysicalMs);
    });

    test('rejects counter outside 0..maxCounter', () {
      expect(() => Hlc(physicalMs: 0, counter: -1, nodeId: 'a'), throwsRangeError);

      expect(() => Hlc(physicalMs: 0, counter: Hlc.maxCounter + 1, nodeId: 'a'), throwsRangeError);
    });

    test('accepts counter boundaries', () {
      expect(Hlc(physicalMs: 0, counter: 0, nodeId: 'a').counter, 0);

      expect(Hlc(physicalMs: 0, counter: Hlc.maxCounter, nodeId: 'a').counter, Hlc.maxCounter);
    });

    test('rejects invalid nodeId', () {
      for (final id in ['', 'a-b', 'a b', 'a.b', 'ação']) {
        expect(() => Hlc(physicalMs: 0, counter: 0, nodeId: id), throwsArgumentError, reason: 'nodeId "$id" should be rejected');
      }
    });

    test('accepts valid nodeId', () {
      expect(Hlc(physicalMs: 0, counter: 0, nodeId: 'aZ09_').nodeId, 'aZ09_');
    });
  });
}
