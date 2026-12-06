import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

void main() {
  const resolver = LastWriterWins();

  Hlc stamp(int physicalMs, int counter, String nodeId) =>
      Hlc(physicalMs: physicalMs, counter: counter, nodeId: nodeId);

  test('wins when the record was never written', () {
    expect(
      resolver.incomingWins(current: null, incoming: stamp(1000, 0, 'node_a')),
      isTrue,
    );
  });

  test('wins with a later physical time', () {
    expect(
      resolver.incomingWins(
        current: stamp(1000, 0, 'node_a'),
        incoming: stamp(1001, 0, 'node_a'),
      ),
      isTrue,
    );
  });

  test('loses with an earlier physical time', () {
    expect(
      resolver.incomingWins(
        current: stamp(1001, 0, 'node_a'),
        incoming: stamp(1000, 0, 'node_a'),
      ),
      isFalse,
    );
  });

  test('loses with the same stamp', () {
    expect(
      resolver.incomingWins(
        current: stamp(1000, 3, 'node_a'),
        incoming: stamp(1000, 3, 'node_a'),
      ),
      isFalse,
    );
  });

  test('wins with a higher counter at the same time', () {
    expect(
      resolver.incomingWins(
        current: stamp(1000, 1, 'node_a'),
        incoming: stamp(1000, 2, 'node_a'),
      ),
      isTrue,
    );
  });

  test('loses with a lower counter at the same time', () {
    expect(
      resolver.incomingWins(
        current: stamp(1000, 2, 'node_a'),
        incoming: stamp(1000, 1, 'node_a'),
      ),
      isFalse,
    );
  });

  test('breaks a tie by node id: the greater id wins', () {
    expect(
      resolver.incomingWins(
        current: stamp(1000, 0, 'node_a'),
        incoming: stamp(1000, 0, 'node_b'),
      ),
      isTrue,
    );
  });

  test('breaks a tie by node id: the lower id loses', () {
    expect(
      resolver.incomingWins(
        current: stamp(1000, 0, 'node_b'),
        incoming: stamp(1000, 0, 'node_a'),
      ),
      isFalse,
    );
  });
}
