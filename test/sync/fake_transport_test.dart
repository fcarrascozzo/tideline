import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

import '../support/fake_transport.dart';
import '../support/mutation_fixtures.dart';

void main() {
  test('accepts every mutation by default, in order', () async {
    final transport = FakeTransport();
    final batch = [upsertMutation(1), upsertMutation(2)];

    final results = await transport.push(batch);

    expect(results, [PushAccepted(mutationId(1)), PushAccepted(mutationId(2))]);
  });

  test('records every batch it receives', () async {
    final transport = FakeTransport();

    await transport.push([upsertMutation(1)]);
    await transport.push([upsertMutation(2), upsertMutation(3)]);

    expect(transport.pushed.length, 2);
    expect(transport.pushed[1].map((m) => m.id), [
      mutationId(2),
      mutationId(3),
    ]);
  });

  test('answers as the test tells it, including by throwing', () async {
    final transport = FakeTransport()
      ..onPush = (batch) async => [PushRejected(batch.first.id, 'invalid')];

    expect(await transport.push([upsertMutation(1)]), [
      PushRejected(mutationId(1), 'invalid'),
    ]);

    transport.onPush = (batch) async => throw const TransportException('down');

    expect(
      () => transport.push([upsertMutation(1)]),
      throwsA(isA<TransportException>()),
    );
  });

  test('answers a pull with nothing by default and records it', () async {
    final transport = FakeTransport();

    final first = await transport.pull(limit: 10);
    final second = await transport.pull(cursor: 'c1', limit: 5);

    expect(first.changes, isEmpty);
    expect(first.nextCursor, 'start');
    expect(second.nextCursor, 'c1');
    expect(transport.pulled, [
      (cursor: null, limit: 10),
      (cursor: 'c1', limit: 5),
    ]);
  });

  test('answers a pull as the test tells it', () async {
    final transport = FakeTransport()
      ..onPull = (cursor, limit) async => PullResult(
        changes: [
          RemoteChange(
            entity: 'task',
            entityId: 't1',
            op: MutationOp.delete,
            payload: null,
            hlc: Hlc(physicalMs: 2000, counter: 1, nodeId: 'server_1'),
          ),
        ],
        nextCursor: 'c2',
        hasMore: true,
      );

    final result = await transport.pull(limit: 10);

    expect(result.changes.single.op, MutationOp.delete);
    expect(result.hasMore, isTrue);
  });
}
