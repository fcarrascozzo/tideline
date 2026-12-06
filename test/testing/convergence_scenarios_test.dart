import 'dart:math';

import 'package:test/test.dart';
import 'package:tideline/testing.dart';
import 'package:tideline/tideline.dart';

/// A network and devices ready for a scenario.
typedef World = ({SimulatedNetwork network, List<SimulatedDevice> devices});

World buildWorld(
  int seed, {
  FaultPlan? plan,
  int deviceCount = 3,
  int batchSize = 50,
  int pageSize = 100,
  int maxAttempts = 5,
}) {
  final network = SimulatedNetwork(seed: seed, plan: plan);
  final devices = [
    for (var i = 0; i < deviceCount; i++)
      SimulatedDevice(
        nodeId: 'device_$i',
        network: network,
        batchSize: batchSize,
        pageSize: pageSize,
        maxAttempts: maxAttempts,
      ),
  ];
  return (network: network, devices: devices);
}

/// Runs random edits and syncs on three devices, with every fault turned on.
///
/// Everything random comes from the seed, so the same seed repeats the run.
Future<World> runChaos(int seed) async {
  final world = buildWorld(
    seed,
    plan: FaultPlan(
      dropRequest: 0.15,
      dropResponse: 0.15,
      duplicate: 0.1,
      delay: 0.1,
      maxDelay: const Duration(seconds: 20),
    ),
    batchSize: 3,
    pageSize: 2,
    maxAttempts: 3,
  );
  final random = Random(seed + 1000);

  for (var step = 0; step < 60; step++) {
    final device = world.devices[random.nextInt(world.devices.length)];
    final id = 't${random.nextInt(4)}';
    final roll = random.nextInt(100);

    if (roll < 50) {
      await device.upsert('task', id, {'step': step, 'by': device.nodeId});
    } else if (roll < 65) {
      await device.delete('task', id);
    } else {
      await device.sync();
    }

    if (random.nextInt(100) < 10) {
      world.network.advance(Duration(milliseconds: 1 + random.nextInt(10000)));
    }
  }

  return world;
}

/// A text with the records and the feed size of the server.
String serverSignature(SimulatedNetwork network) {
  final records = [
    for (var i = 0; i < 4; i++)
      't$i=${network.server.recordOf('task', 't$i')}'
          '@${network.server.hlcOf('task', 't$i')?.encode()}',
  ];
  return '${records.join(';')};changes=${network.server.changeCount}';
}

void main() {
  group('scenarios', () {
    test('a lost answer is resent and applied once', () async {
      final (:network, :devices) = buildWorld(
        1,
        plan: FaultPlan(dropResponse: 1),
        deviceCount: 1,
      );
      final a = devices.single;
      await a.upsert('task', 't1', {'title': 'x'});
      await a.sync();
      expect(network.server.changeCount, 1);

      await settle(network, devices);

      expect(network.server.changeCount, 1);
      expect((await a.store.counts())[MutationStage.acked], 0);
      expect(await divergences(network, devices), isEmpty);
    });

    test('an old send that arrives late does not undo a newer one', () async {
      final (:network, :devices) = buildWorld(2, deviceCount: 2);
      final [a, b] = devices;
      await a.upsert('task', 't1', {'title': 'old'});
      network.plan = FaultPlan(delay: 1);
      await a.sync();
      network.plan = FaultPlan.none;
      await a.upsert('task', 't1', {'title': 'new'});
      await a.sync();

      await settle(network, devices);

      expect(network.server.recordOf('task', 't1'), {'title': 'new'});
      expect(await b.store.recordOf('task', 't1'), {'title': 'new'});
      expect(await divergences(network, devices), isEmpty);
    });

    test('a delete after a concurrent edit wins everywhere', () async {
      final (:network, :devices) = buildWorld(3, deviceCount: 2);
      final [a, b] = devices;
      await a.upsert('task', 't1', {'title': 'base'});
      await settle(network, devices);
      network.advance(const Duration(seconds: 1));
      await b.upsert('task', 't1', {'title': 'edited'});
      network.advance(const Duration(seconds: 1));
      await a.delete('task', 't1');

      await settle(network, devices);

      expect(network.server.recordOf('task', 't1'), isNull);
      expect(await a.store.recordOf('task', 't1'), isNull);
      expect(await b.store.recordOf('task', 't1'), isNull);
      expect(await divergences(network, devices), isEmpty);
    });

    test('an edit after a concurrent delete brings the record back', () async {
      final (:network, :devices) = buildWorld(4, deviceCount: 2);
      final [a, b] = devices;
      await a.upsert('task', 't1', {'title': 'base'});
      await settle(network, devices);
      network.advance(const Duration(seconds: 1));
      await a.delete('task', 't1');
      network.advance(const Duration(seconds: 1));
      await b.upsert('task', 't1', {'title': 'back'});

      await settle(network, devices);

      expect(network.server.recordOf('task', 't1'), {'title': 'back'});
      expect(await a.store.recordOf('task', 't1'), {'title': 'back'});
      expect(await divergences(network, devices), isEmpty);
    });

    test('concurrent edits of one record end with the later one', () async {
      final (:network, :devices) = buildWorld(5, deviceCount: 2);
      final [a, b] = devices;
      await a.upsert('task', 't1', {'title': 'first'});
      network.advance(const Duration(seconds: 1));
      await b.upsert('task', 't1', {'title': 'second'});

      await settle(network, devices);

      expect(network.server.recordOf('task', 't1'), {'title': 'second'});
      expect(await a.store.recordOf('task', 't1'), {'title': 'second'});
      expect(await b.store.recordOf('task', 't1'), {'title': 'second'});
    });

    test('a network that duplicates every request applies each once', () async {
      final (:network, :devices) = buildWorld(6, plan: FaultPlan(duplicate: 1));
      for (final device in devices) {
        for (var i = 0; i < 5; i++) {
          await device.upsert('task', '${device.nodeId}_$i', {'i': i});
        }
      }

      await settle(network, devices);

      expect(network.server.changeCount, 15);
      expect(await divergences(network, devices), isEmpty);
    });

    test('tiny batches and pages still deliver everything', () async {
      final (:network, :devices) = buildWorld(
        7,
        deviceCount: 2,
        batchSize: 1,
        pageSize: 1,
      );
      final [a, b] = devices;
      for (var i = 0; i < 10; i++) {
        await a.upsert('task', 't$i', {'i': i});
      }

      await settle(network, devices);

      for (var i = 0; i < 10; i++) {
        expect(await b.store.recordOf('task', 't$i'), {'i': i});
      }
    });
  });

  group('chaos', () {
    test('three devices converge in 200 seeds, with every fault on', () async {
      for (var seed = 1; seed <= 200; seed++) {
        final (:network, :devices) = await runChaos(seed);

        await settle(network, devices);

        expect(
          await divergences(network, devices),
          isEmpty,
          reason: 'seed $seed did not converge',
        );
        for (final device in devices) {
          final counts = await device.store.counts();
          expect(
            [
              counts[MutationStage.pending],
              counts[MutationStage.inFlight],
              counts[MutationStage.failed],
            ],
            [0, 0, 0],
            reason:
                'seed $seed left mutations in the queue of ${device.nodeId}',
          );
        }
      }
    });

    test('the same seed gives the same run', () async {
      for (var seed = 1; seed <= 10; seed++) {
        final first = await runChaos(seed);
        await settle(first.network, first.devices);
        final again = await runChaos(seed);
        await settle(again.network, again.devices);

        expect(
          serverSignature(again.network),
          serverSignature(first.network),
          reason: 'seed $seed gave two different runs',
        );
        expect(again.network.nowMs(), first.network.nowMs());
      }
    });
  });
}
