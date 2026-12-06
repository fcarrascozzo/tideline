import 'package:test/test.dart';
import 'package:tideline/testing.dart';
import 'package:tideline/tideline.dart';

void main() {
  late SimulatedNetwork network;

  setUp(() {
    network = SimulatedNetwork(seed: 1);
  });

  SimulatedDevice deviceNamed(String nodeId, {int maxAttempts = 5}) =>
      SimulatedDevice(
        nodeId: nodeId,
        network: network,
        maxAttempts: maxAttempts,
      );

  Future<int> countOf(SimulatedDevice device, MutationStage stage) async =>
      (await device.store.counts())[stage]!;

  group('divergences', () {
    test('is empty when the devices and the server agree', () async {
      final a = deviceNamed('device_a');
      final b = deviceNamed('device_b');
      await a.upsert('task', 't1', {'title': 'x'});
      await a.sync();
      await b.sync();

      expect(await divergences(network, [a, b]), isEmpty);
    });

    test('is empty when no device edited anything', () async {
      expect(await divergences(network, [deviceNamed('device_a')]), isEmpty);
    });

    test('names the device that is behind, with the seed', () async {
      final a = deviceNamed('device_a');
      final b = deviceNamed('device_b');
      await a.upsert('task', 't1', {'title': 'x'});
      await a.sync();

      final found = await divergences(network, [a, b]);

      expect(found, hasLength(1));
      expect(found.single, contains('seed 1'));
      expect(found.single, contains('task/t1'));
      expect(found.single, contains('device_b'));
    });

    test('finds a change the server never received', () async {
      final a = deviceNamed('device_a');
      await a.upsert('task', 't1', {'title': 'x'});

      final found = await divergences(network, [a]);

      expect(found, hasLength(1));
      expect(found.single, contains('device_a'));
    });
  });

  group('settle', () {
    test('returns at once when there are no devices', () async {
      await settle(network, []);
    });

    test('sends everything a device has queued', () async {
      final a = deviceNamed('device_a');
      for (final id in ['a', 'b', 'c']) {
        await a.upsert('task', id, {'title': id});
      }

      await settle(network, [a]);

      expect(await countOf(a, MutationStage.pending), 0);
      expect(await countOf(a, MutationStage.acked), 0);
      expect(network.server.changeCount, 3);
    });

    test('brings the devices to the same records', () async {
      final a = deviceNamed('device_a');
      final b = deviceNamed('device_b');
      await a.upsert('task', 'from_a', {'title': 'a'});
      await b.upsert('task', 'from_b', {'title': 'b'});

      await settle(network, [a, b]);

      expect(await a.store.recordOf('task', 'from_b'), {'title': 'b'});
      expect(await b.store.recordOf('task', 'from_a'), {'title': 'a'});
      expect(await divergences(network, [a, b]), isEmpty);
    });

    test('works even when every call would fail', () async {
      final a = deviceNamed('device_a');
      network.plan = FaultPlan(dropRequest: 1);
      await a.upsert('task', 't1', {'title': 'x'});

      await settle(network, [a]);

      expect(network.server.recordOf('task', 't1'), {'title': 'x'});
    });

    test('brings the fault plan back when it ends', () async {
      final plan = FaultPlan(dropRequest: 0.5);
      network.plan = plan;

      await settle(network, [deviceNamed('device_a')]);

      expect(network.plan, same(plan));
    });

    test('puts back a mutation that reached the attempt limit', () async {
      final a = deviceNamed('device_a', maxAttempts: 1);
      await a.upsert('task', 't1', {'title': 'x'});
      network.plan = FaultPlan(dropRequest: 1);
      await a.sync();
      expect(await countOf(a, MutationStage.failed), 1);

      await settle(network, [a]);

      expect(await countOf(a, MutationStage.failed), 0);
      expect(network.server.recordOf('task', 't1'), {'title': 'x'});
    });

    test(
      'delivers the requests that were held and applies them once',
      () async {
        final a = deviceNamed('device_a');
        await a.upsert('task', 't1', {'title': 'x'});
        network.plan = FaultPlan(delay: 1);
        await a.sync();
        expect(network.heldCount, greaterThan(0));

        await settle(network, [a]);

        expect(network.heldCount, 0);
        expect(network.server.changeCount, 1);
        expect(await divergences(network, [a]), isEmpty);
      },
    );

    test('throws with the seed when it does not settle in time', () async {
      final a = deviceNamed('device_a');
      await a.upsert('task', 't1', {'title': 'x'});

      await expectLater(
        settle(network, [a], maxRounds: 0),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('seed 1'),
          ),
        ),
      );
    });
  });
}
