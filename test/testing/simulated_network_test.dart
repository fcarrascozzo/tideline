import 'package:test/test.dart';
import 'package:tideline/testing.dart';
import 'package:tideline/tideline.dart';

void main() {
  test('is a Clock that starts at the given time', () {
    final Clock clock = SimulatedNetwork(seed: 1, startMs: 5000);

    expect(clock.nowMs(), 5000);
  });

  test('advance moves the virtual time', () {
    final network = SimulatedNetwork(seed: 1, startMs: 5000);

    network.advance(const Duration(seconds: 2));

    expect(network.nowMs(), 7000);
  });

  test('advance rejects a negative duration', () {
    final network = SimulatedNetwork(seed: 1);

    expect(
      () => network.advance(const Duration(milliseconds: -1)),
      throwsArgumentError,
    );
  });

  test('each call spends a latency inside the limits', () {
    final network = SimulatedNetwork(
      seed: 1,
      startMs: 0,
      minLatencyMs: 10,
      maxLatencyMs: 20,
    );

    for (var i = 0; i < 100; i++) {
      final before = network.nowMs();
      network.spendLatency();
      expect(network.nowMs() - before, inInclusiveRange(10, 20));
    }
  });

  test('rejects a latency range that makes no sense', () {
    expect(
      () => SimulatedNetwork(seed: 1, minLatencyMs: -1),
      throwsArgumentError,
    );
    expect(
      () => SimulatedNetwork(seed: 1, minLatencyMs: 10, maxLatencyMs: 5),
      throwsArgumentError,
    );
  });

  test('has no faults by default', () {
    final network = SimulatedNetwork(seed: 1);

    expect([
      for (var i = 0; i < 50; i++) network.nextFault(),
    ], everyElement(NetworkFault.none));
  });

  test('the same seed gives the same faults, and another seed does not', () {
    final plan = FaultPlan(
      dropRequest: 0.2,
      delay: 0.2,
      dropResponse: 0.2,
      duplicate: 0.2,
    );
    List<NetworkFault> draw(int seed) {
      final network = SimulatedNetwork(seed: seed, plan: plan);
      return [for (var i = 0; i < 50; i++) network.nextFault()];
    }

    expect(draw(1), draw(1));
    expect(draw(1), isNot(draw(2)));
  });

  test('the same seed gives the same latencies', () {
    List<int> run(int seed) {
      final network = SimulatedNetwork(seed: seed, startMs: 0);
      return [
        for (var i = 0; i < 20; i++)
          () {
            network.spendLatency();
            return network.nowMs();
          }(),
      ];
    }

    expect(run(1), run(1));
  });

  test('newRandom gives the same sequence for the same seed', () {
    final a = SimulatedNetwork(seed: 7).newRandom();
    final b = SimulatedNetwork(seed: 7).newRandom();

    expect(
      [for (var i = 0; i < 10; i++) a.nextInt(1000)],
      [for (var i = 0; i < 10; i++) b.nextInt(1000)],
    );
  });

  test('a held delivery runs when the time reaches it', () {
    final network = SimulatedNetwork(seed: 1);
    var delivered = false;
    network.hold(const Duration(milliseconds: 100), () => delivered = true);

    network.advance(const Duration(milliseconds: 99));
    expect(delivered, isFalse);
    expect(network.heldCount, 1);

    network.advance(const Duration(milliseconds: 1));
    expect(delivered, isTrue);
    expect(network.heldCount, 0);
  });

  test('held deliveries run in due order, and ties in holding order', () {
    final network = SimulatedNetwork(seed: 1);
    final log = <String>[];
    network.hold(const Duration(milliseconds: 200), () => log.add('b'));
    network.hold(const Duration(milliseconds: 100), () => log.add('a'));
    network.hold(const Duration(milliseconds: 100), () => log.add('c'));

    network.advance(const Duration(milliseconds: 300));

    expect(log, ['a', 'c', 'b']);
  });

  test('deliverAll runs everything held, whatever its time', () {
    final network = SimulatedNetwork(seed: 1);
    final log = <int>[];
    network.hold(const Duration(hours: 1), () => log.add(1));
    network.hold(const Duration(days: 1), () => log.add(2));

    network.deliverAll();

    expect(log, [1, 2]);
    expect(network.heldCount, 0);
  });

  test('a delivery that holds another one does not lose it', () {
    final network = SimulatedNetwork(seed: 1);
    final log = <int>[];
    network.hold(const Duration(milliseconds: 10), () {
      log.add(1);
      network.hold(const Duration(milliseconds: 10), () => log.add(2));
    });

    network.advance(const Duration(milliseconds: 10));
    expect(log, [1]);
    expect(network.heldCount, 1);

    network.advance(const Duration(milliseconds: 10));
    expect(log, [1, 2]);
  });

  test('spending latency delivers what became due', () {
    final network = SimulatedNetwork(seed: 1, minLatencyMs: 5, maxLatencyMs: 5);
    var delivered = false;
    network.hold(const Duration(milliseconds: 1), () => delivered = true);

    network.spendLatency();

    expect(delivered, isTrue);
  });

  test('a held delay lasts between 1 ms and the maximum', () {
    final network = SimulatedNetwork(
      seed: 1,
      plan: FaultPlan(maxDelay: const Duration(seconds: 5)),
    );

    for (var i = 0; i < 100; i++) {
      expect(network.nextDelay().inMilliseconds, inInclusiveRange(1, 5000));
    }
  });
}
