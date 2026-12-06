import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

import '../support/fake_clock.dart';
import '../support/fake_transport.dart';
import '../support/mutation_fixtures.dart';

void main() {
  late InMemoryLocalStore store;
  late FakeTransport transport;
  late SyncEngine engine;

  setUp(() {
    store = InMemoryLocalStore(nodeId: 'device_1');
    transport = FakeTransport();
    engine = SyncEngine(
      outbox: store,
      records: store,
      clock: HlcClock(nodeId: 'device_1', clock: FakeClock(5000)),
      transport: transport,
      purgeAcked: false,
    );
  });

  Future<MutationStatus> statusOf(int n) async =>
      (await store.mutationOf(mutationId(n)))!.status;

  group('syncOnce', () {
    test('pushes and pulls in one pass and reports both', () async {
      await store.enqueue(upsertMutation(1));

      final report = await engine.syncOnce();

      expect(
        report,
        const SyncReport(
          push: PushReport(accepted: 1),
          pull: PullReport(pages: 1),
        ),
      );
    });

    test('says there is more to push when the batch left some', () async {
      engine = SyncEngine(
        outbox: store,
        records: store,
        clock: HlcClock(nodeId: 'device_1', clock: FakeClock(5000)),
        transport: transport,
        batchSize: 1,
      );
      await store.enqueue(upsertMutation(1, entityId: 'a'));
      await store.enqueue(upsertMutation(2, entityId: 'b'));

      final report = await engine.syncOnce();

      expect(report.hasMorePending, isTrue);
    });

    test('pushes before it pulls', () async {
      final calls = <String>[];
      transport.onPush = (batch) async {
        calls.add('push');
        return [for (final m in batch) PushAccepted(m.id)];
      };
      transport.onPull = (cursor, limit) async {
        calls.add('pull');
        return PullResult(changes: const [], nextCursor: 'c1');
      };
      await store.enqueue(upsertMutation(1));

      await engine.syncOnce();

      expect(calls, ['push', 'pull']);
    });

    test('says how long to wait when the push failed', () async {
      transport.onPush = (batch) async => [
        for (final m in batch) PushFailed(m.id, 'busy'),
      ];
      await store.enqueue(upsertMutation(1));

      final report = await engine.syncOnce();

      expect(report.push.failed, 1);
      expect(report.retryAfter, const Duration(seconds: 2));
    });

    test('a pull failure goes up after the push was recorded', () async {
      transport.onPull = (cursor, limit) async =>
          throw const TransportException('offline');
      await store.enqueue(upsertMutation(1));

      await expectLater(engine.syncOnce(), throwsA(isA<TransportException>()));

      expect(await statusOf(1), isA<MutationAcked>());
    });

    test('does not pull when the push throws', () async {
      transport.onPush = (batch) async => throw StateError('bug');
      await store.enqueue(upsertMutation(1));

      await expectLater(engine.syncOnce(), throwsStateError);

      expect(transport.pulled, isEmpty);
    });
  });

  group('recoverOrphans', () {
    test('puts back what a crash left in flight', () async {
      await store.enqueue(upsertMutation(1));
      await store.claimPending(limit: 10);

      await engine.recoverOrphans();

      expect(await statusOf(1), MutationPending(1));
    });

    test('fails an orphan that reached the attempt limit', () async {
      engine = SyncEngine(
        outbox: store,
        records: store,
        clock: HlcClock(nodeId: 'device_1', clock: FakeClock(5000)),
        transport: transport,
        maxAttempts: 1,
      );
      await store.enqueue(upsertMutation(1));
      await store.claimPending(limit: 10);

      await engine.recoverOrphans();

      expect(await statusOf(1), isA<MutationFailed>());
    });
  });
}
