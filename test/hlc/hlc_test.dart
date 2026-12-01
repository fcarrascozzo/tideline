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
      expect(
        () => Hlc(physicalMs: -1, counter: 0, nodeId: 'a'),
        throwsRangeError,
      );
      expect(
        () => Hlc(physicalMs: Hlc.maxPhysicalMs + 1, counter: 0, nodeId: 'a'),
        throwsRangeError,
      );
    });

    test('accepts physicalMs boundaries', () {
      expect(Hlc(physicalMs: 0, counter: 0, nodeId: 'a').physicalMs, 0);

      expect(
        Hlc(physicalMs: Hlc.maxPhysicalMs, counter: 0, nodeId: 'a').physicalMs,
        Hlc.maxPhysicalMs,
      );
    });

    test('rejects counter outside 0..maxCounter', () {
      expect(
        () => Hlc(physicalMs: 0, counter: -1, nodeId: 'a'),
        throwsRangeError,
      );

      expect(
        () => Hlc(physicalMs: 0, counter: Hlc.maxCounter + 1, nodeId: 'a'),
        throwsRangeError,
      );
    });

    test('accepts counter boundaries', () {
      expect(Hlc(physicalMs: 0, counter: 0, nodeId: 'a').counter, 0);

      expect(
        Hlc(physicalMs: 0, counter: Hlc.maxCounter, nodeId: 'a').counter,
        Hlc.maxCounter,
      );
    });

    test('rejects invalid nodeId', () {
      for (final id in ['', 'a-b', 'a b', 'a.b', 'ação', 'a\n']) {
        expect(
          () => Hlc(physicalMs: 0, counter: 0, nodeId: id),
          throwsArgumentError,
          reason: 'nodeId "$id" should be rejected',
        );
      }
    });

    test('accepts valid nodeId', () {
      expect(Hlc(physicalMs: 0, counter: 0, nodeId: 'aZ09_').nodeId, 'aZ09_');
    });

    test('accepts a nodeId at the maximum length', () {
      final id = 'a' * Hlc.maxNodeIdLength;

      expect(Hlc(physicalMs: 0, counter: 0, nodeId: id).nodeId, id);
    });

    test('rejects a nodeId above the maximum length', () {
      expect(
        () => Hlc(
          physicalMs: 0,
          counter: 0,
          nodeId: 'a' * (Hlc.maxNodeIdLength + 1),
        ),
        throwsArgumentError,
      );
    });
  });

  group('Hlc encoding', () {
    test('encodes using fixed-width lowercase hex', () {
      final hlc = Hlc(physicalMs: 0x18c5f2a, counter: 3, nodeId: 'device_7');

      expect(hlc.encode(), '0000018c5f2a-0003-device_7');
    });

    test('encodes the boundaries', () {
      expect(
        Hlc(physicalMs: 0, counter: 0, nodeId: 'a').encode(),
        '000000000000-0000-a',
      );
      expect(
        Hlc(
          physicalMs: Hlc.maxPhysicalMs,
          counter: Hlc.maxCounter,
          nodeId: 'a',
        ).encode(),
        'ffffffffffff-ffff-a',
      );
    });

    test('toString returns the encoded form', () {
      final hlc = Hlc(physicalMs: 1, counter: 2, nodeId: 'a');

      expect(hlc.toString(), hlc.encode());
    });

    test('text order matches compareTo order', () {
      final hlcs = [
        Hlc(physicalMs: 10, counter: 0, nodeId: 'a'),
        Hlc(physicalMs: 10, counter: 1, nodeId: 'a'),
        Hlc(physicalMs: 10, counter: 0, nodeId: 'b'),
        Hlc(physicalMs: 9, counter: Hlc.maxCounter, nodeId: 'z'),
        Hlc(physicalMs: 0x100, counter: 0, nodeId: 'a'),
        Hlc(physicalMs: 0xff, counter: 0, nodeId: 'a'),
        Hlc(
          physicalMs: Hlc.maxPhysicalMs,
          counter: Hlc.maxCounter,
          nodeId: 'z',
        ),
      ];

      final byCompare = [...hlcs]..sort();
      final byText = [...hlcs]
        ..sort((a, b) => a.encode().compareTo(b.encode()));

      expect(byText, byCompare);
    });
  });

  group('Hlc.parse', () {
    test('round-trips with encode', () {
      final hlcs = [
        Hlc(physicalMs: 0, counter: 0, nodeId: 'a'),
        Hlc(physicalMs: 0x18c5f2a, counter: 3, nodeId: 'device_7'),
        Hlc(
          physicalMs: Hlc.maxPhysicalMs,
          counter: Hlc.maxCounter,
          nodeId: 'Z9_',
        ),
      ];

      for (final hlc in hlcs) {
        expect(Hlc.parse(hlc.encode()), hlc);
      }
    });

    test('rejects text that is not in the canonical format', () {
      const invalid = [
        '',
        'garbage',
        '0000018c5f2a-0003',
        '0000018c5f2a-0003-',
        '0000018c5f2a-0003-a-b',
        '0000018C5F2A-0003-a',
        '18c5f2a-0003-a',
        '0000018c5f2a-00003-a',
        'gggggggggggg-0003-a',
        ' 0000018c5f2a-0003-a',
        '0000018c5f2a-0003-a\n',
      ];

      for (final text in invalid) {
        expect(
          () => Hlc.parse(text),
          throwsFormatException,
          reason: '"$text" should be rejected',
        );
      }
    });

    test('rejects a nodeId above the maximum length', () {
      final tooLong = 'a' * (Hlc.maxNodeIdLength + 1);

      expect(
        () => Hlc.parse('000000000000-0000-$tooLong'),
        throwsFormatException,
      );
    });
  });

  group('Hlc.isValidNodeId', () {
    test('accepts letters, digits and underscore up to the limit', () {
      expect(Hlc.isValidNodeId('device_7'), isTrue);
      expect(Hlc.isValidNodeId('A'), isTrue);
      expect(Hlc.isValidNodeId('a' * Hlc.maxNodeIdLength), isTrue);
    });

    test('rejects empty, too long and invalid characters', () {
      expect(Hlc.isValidNodeId(''), isFalse);
      expect(Hlc.isValidNodeId('a' * (Hlc.maxNodeIdLength + 1)), isFalse);
      expect(Hlc.isValidNodeId('my-node'), isFalse);
      expect(Hlc.isValidNodeId('nó'), isFalse);
      expect(Hlc.isValidNodeId('a b'), isFalse);
    });
  });
}
