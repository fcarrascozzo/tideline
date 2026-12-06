// ignore_for_file: avoid_print

import 'package:tideline/testing.dart';
import 'package:tideline/tideline.dart';

/// A transport that accepts everything and has nothing to pull.
///
/// A real app writes one that talks to its own server.
final class DemoTransport implements RemoteTransport {
  @override
  Future<List<PushResult>> push(List<Mutation> batch) async => [
    for (final mutation in batch) PushAccepted(mutation.id),
  ];

  @override
  Future<PullResult> pull({String? cursor, required int limit}) async =>
      PullResult(changes: const [], nextCursor: cursor ?? 'start');
}

/// One device: save a change locally, then sync it.
Future<void> syncOneDevice() async {
  final clock = HlcClock(nodeId: 'device_7', clock: const SystemClock());
  final ids = UuidV7IdGenerator(clock: const SystemClock());
  final store = InMemoryLocalStore(nodeId: 'device_7');
  final engine = SyncEngine(
    outbox: store,
    records: store,
    clock: clock,
    transport: DemoTransport(),
  );

  await engine.recoverOrphans(); // once, when the app starts

  await store.applyLocal(
    Mutation.upsert(
      id: ids.next(),
      entity: 'task',
      entityId: 't1',
      payload: {'title': 'Buy milk'},
      hlc: clock.send(),
    ),
  );

  final report = await engine.syncOnce();

  print('accepted: ${report.push.accepted}'); // accepted: 1
  print('rejected: ${report.push.rejections}'); // rejected: []
  print('more to send: ${report.hasMorePending}'); // more to send: false
}

/// Two devices edit the same record on a bad network and still agree.
Future<void> testWithTheSimulator() async {
  final network = SimulatedNetwork(
    seed: 42,
    plan: FaultPlan(
      dropRequest: 0.2,
      dropResponse: 0.2,
      duplicate: 0.1,
      delay: 0.1,
    ),
  );
  final phone = SimulatedDevice(nodeId: 'phone', network: network);
  final tablet = SimulatedDevice(nodeId: 'tablet', network: network);

  await phone.upsert('task', 't1', {'title': 'Buy milk'});
  await tablet.upsert('task', 't1', {'title': 'Buy oat milk'});
  await phone.sync();
  await tablet.sync();

  await settle(network, [phone, tablet]);

  print(await divergences(network, [phone, tablet])); // []
  print(await phone.store.recordOf('task', 't1')); // {title: Buy oat milk}
}

Future<void> main() async {
  await syncOneDevice();
  await testWithTheSimulator();
}
