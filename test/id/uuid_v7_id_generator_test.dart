import 'dart:math';

import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/id/uuid_v7_id_generator.dart';
import 'package:tideline/src/mutation/mutation.dart';

import '../support/fake_clock.dart';

const _someTimeMs = 0x018f3b7e1c2d;

String _timePart(String id) => id.substring(0, 8) + id.substring(9, 13);

void main() {
  late FakeClock clock;
  late UuidV7IdGenerator generator;

  setUp(() {
    clock = FakeClock(_someTimeMs);
    generator = UuidV7IdGenerator(clock: clock, random: Random(1));
  });

  test('produces a version 7 UUID that a Mutation accepts', () {
    final id = generator.next();

    expect(id[14], '7');
    expect('89ab'.contains(id[19]), isTrue);
    expect(
      () => Mutation.delete(
        id: id,
        entity: 'task',
        entityId: 't1',
        hlc: Hlc(physicalMs: 1, counter: 0, nodeId: 'a'),
      ),
      returnsNormally,
    );
  });

  test('puts the injected clock reading in the time part', () {
    expect(_timePart(generator.next()), '018f3b7e1c2d');
  });

  test('gives different ids within the same millisecond', () {
    final ids = {for (var i = 0; i < 100; i++) generator.next()};

    expect(ids.length, 100);
  });

  test('sorts as text in the order of the clock', () {
    final earlier = generator.next();
    clock.currentMs += 1;
    final later = generator.next();

    expect(earlier.compareTo(later), isNegative);
  });

  test('rejects a clock reading outside 48 bits', () {
    clock.currentMs = -1;
    expect(() => generator.next(), throwsA(isA<RangeError>()));

    clock.currentMs = Hlc.maxPhysicalMs + 1;
    expect(() => generator.next(), throwsA(isA<RangeError>()));
  });
}
