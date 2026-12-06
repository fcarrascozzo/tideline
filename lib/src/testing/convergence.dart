import 'package:collection/collection.dart';

import '../mutation/mutation_stage.dart';
import '../sync/sync_report.dart';
import 'fault_plan.dart';
import 'simulated_device.dart';
import 'simulated_network.dart';

const DeepCollectionEquality _equality = DeepCollectionEquality();

/// Syncs [devices] until nothing more moves, with the faults of [network]
/// turned off.
///
/// It first delivers every held request and puts back in the queue every
/// failed mutation, even those that reached the attempt limit, so the test does
/// not depend on dead mutations. Then it runs rounds, each device syncing while
/// it has pending mutations, until a whole round sends and applies nothing. The
/// original fault plan of the network comes back when it ends.
///
/// Throws a [StateError] with the seed if it does not settle in [maxRounds]
/// rounds.
Future<void> settle(
  SimulatedNetwork network,
  List<SimulatedDevice> devices, {
  int maxRounds = 100,
}) async {
  final plan = network.plan;
  network.plan = FaultPlan.none;

  try {
    network.deliverAll();

    for (final device in devices) {
      final failed = await device.store.mutationsIn({MutationStage.failed});
      for (final mutation in failed) {
        await device.store.requeue(mutation.id);
      }
    }

    for (var round = 0; round < maxRounds; round++) {
      var moved = false;

      for (final device in devices) {
        SyncReport report;
        do {
          report = (await device.sync())!;
          final push = report.push;
          if (push.accepted + push.rejected + push.failed > 0 ||
              report.pull.applied > 0) {
            moved = true;
          }
        } while (report.hasMorePending);
      }

      if (!moved) return;
    }

    throw StateError(
      'The simulation did not settle after $maxRounds rounds '
      '(seed ${network.seed})',
    );
  } finally {
    network.plan = plan;
  }
}

/// Compares every record the [devices] touched with the server.
///
/// Returns one text per difference, or an empty list when everything agrees.
/// Each text names the seed, the record and the device. Compare the record and
/// the stamp of the last write.
Future<List<String>> divergences(
  SimulatedNetwork network,
  List<SimulatedDevice> devices,
) async {
  final keys = {for (final device in devices) ...device.touched}.toList()
    ..sort((a, b) => '${a.$1}/${a.$2}'.compareTo('${b.$1}/${b.$2}'));

  final found = <String>[];

  for (final (entity, entityId) in keys) {
    final expected = network.server.recordOf(entity, entityId);
    final expectedHlc = network.server.hlcOf(entity, entityId);

    for (final device in devices) {
      final actual = await device.store.recordOf(entity, entityId);
      final actualHlc = await device.store.hlcOf(entity, entityId);

      if (!_equality.equals(expected, actual) || expectedHlc != actualHlc) {
        found.add(
          'seed ${network.seed}: $entity/$entityId on ${device.nodeId} has '
          '$actual at $actualHlc, the server has $expected at $expectedHlc',
        );
      }
    }
  }

  return found;
}
