import 'package:test/test.dart';
import 'package:tideline/testing.dart';
import 'package:tideline/tideline.dart';

void main() {
  late SimulatedNetwork network;

  setUp(() {
    network = SimulatedNetwork(seed: 1);
  });

  SimulatedDevice deviceNamed(String nodeId) =>
      SimulatedDevice(nodeId: nodeId, network: network);

  Future<int> countOf(SimulatedDevice device, MutationStage stage) async =>
      (await device.store.counts())[stage]!;

  test('upsert saves the record and queues a pending mutation', () async {
    final device = deviceNamed('device_a');

    await device.upsert('task', 't1', {'title': 'Buy milk'});

    expect(await device.store.recordOf('task', 't1'), {'title': 'Buy milk'});
    expect(await countOf(device, MutationStage.pending), 1);
  });

  test('delete removes the record and queues a pending mutation', () async {
    final device = deviceNamed('device_a');
    await device.upsert('task', 't1', {'title': 'Buy milk'});

    await device.delete('task', 't1');

    expect(await device.store.recordOf('task', 't1'), isNull);
    expect(await device.store.hlcOf('task', 't1'), isNotNull);
    expect(await countOf(device, MutationStage.pending), 2);
  });

  test('every edit gets its own mutation id', () async {
    final device = deviceNamed('device_a');

    await device.upsert('task', 't1', {'title': 'a'});
    await device.upsert('task', 't1', {'title': 'b'});

    final ids = (await device.store.mutationsIn({MutationStage.pending}))
        .map((m) => m.id)
        .toSet();
    expect(ids, hasLength(2));
  });

  test('the ids repeat for the same seed', () async {
    Future<List<String>> idsFor(int seed) async {
      final other = SimulatedNetwork(seed: seed);
      final device = SimulatedDevice(nodeId: 'device_a', network: other);
      await device.upsert('task', 't1', {'title': 'a'});
      await device.upsert('task', 't2', {'title': 'b'});
      final pending = await device.store.mutationsIn({MutationStage.pending});
      return [for (final m in pending) m.id];
    }

    expect(await idsFor(1), await idsFor(1));
    expect(await idsFor(1), isNot(await idsFor(2)));
  });

  test('the stamp of an edit comes from the virtual time', () async {
    final device = deviceNamed('device_a');
    network.advance(const Duration(seconds: 3));

    await device.upsert('task', 't1', {'title': 'a'});

    final hlc = await device.store.hlcOf('task', 't1');
    expect(hlc!.physicalMs, network.nowMs());
    expect(hlc.nodeId, 'device_a');
  });

  test('keeps track of the records it edited, and cannot be changed', () async {
    final device = deviceNamed('device_a');

    await device.upsert('task', 'a', {'title': 'x'});
    await device.delete('task', 'b');

    expect(device.touched, {('task', 'a'), ('task', 'b')});
    expect(() => device.touched.add(('x', 'y')), throwsUnsupportedError);
  });

  test('sync sends the queue to the server', () async {
    final device = deviceNamed('device_a');
    await device.upsert('task', 't1', {'title': 'Buy milk'});

    final report = await device.sync();

    expect(report!.push.accepted, 1);
    expect(network.server.recordOf('task', 't1'), {'title': 'Buy milk'});
    expect(await countOf(device, MutationStage.acked), 0);
  });

  test('sync brings the changes of another device', () async {
    final a = deviceNamed('device_a');
    final b = deviceNamed('device_b');
    await a.upsert('task', 't1', {'title': 'from a'});
    await a.sync();

    final report = await b.sync();

    expect(report!.pull.applied, 1);
    expect(await b.store.recordOf('task', 't1'), {'title': 'from a'});
  });

  test('sync gives null when the pull fails', () async {
    final device = deviceNamed('device_a');
    await device.upsert('task', 't1', {'title': 'x'});
    network.plan = FaultPlan(dropRequest: 1);

    expect(await device.sync(), isNull);
    expect(await countOf(device, MutationStage.failed), 1);
  });
}
