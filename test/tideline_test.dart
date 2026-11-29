import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

void main() {
  test('exposes the HLC API through the public library', () {
    final hlcClock = HlcClock(nodeId: 'a', clock: const SystemClock());

    final first = hlcClock.send();

    expect(hlcClock.send().compareTo(first), isPositive);
  });
}
