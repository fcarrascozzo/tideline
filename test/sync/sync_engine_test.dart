import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

import '../support/fake_clock.dart';
import '../support/fake_transport.dart';
import '../support/mutation_fixtures.dart';

void main() {
  late InMemoryLocalStore store;
  late FakeTransport transport;
  late HlcClock clock;
  late SyncEngine engine;

  setUp(() {
    store = InMemoryLocalStore(nodeId: 'device_1');
    transport = FakeTransport();
    clock = HlcClock(nodeId: 'device_1', clock: FakeClock(1000));
    engine = SyncEngine(
      outbox: store,
      records: store,
      clock: clock,
      transport: transport,
    );
  });

  Future<MutationStatus> statusOf(int n) async =>
      (await store.mutationOf(mutationId(n)))!.status;

  Future<void> enqueue(int n) =>
      store.enqueue(upsertMutation(n, entityId: 'record_$n'));

  void answerWith(PushResult Function(Mutation m) answer) {
    transport.onPush = (batch) async => [for (final m in batch) answer(m)];
  }

  group('pushOnce', () {
    test('does nothing, and does not call the transport, when empty', () async {
      final report = await engine.pushOnce();

      expect(report, const PushReport());
      expect(transport.pushed, isEmpty);
    });

    test('sends the pending mutations, oldest first, and acks them', () async {
      await enqueue(3);
      await enqueue(1);
      await enqueue(2);

      final report = await engine.pushOnce();

      expect(transport.pushed.single.map((m) => m.id), [
        mutationId(1),
        mutationId(2),
        mutationId(3),
      ]);
      expect(await statusOf(1), isA<MutationAcked>());
      expect(await statusOf(3), isA<MutationAcked>());
      expect(report, const PushReport(accepted: 3));
    });

    test('sends at most one batch and leaves the rest pending', () async {
      engine = SyncEngine(
        outbox: store,
        records: store,
        clock: clock,
        transport: transport,
        batchSize: 2,
      );
      await enqueue(1);
      await enqueue(2);
      await enqueue(3);

      await engine.pushOnce();

      expect(transport.pushed.single, hasLength(2));
      expect(await statusOf(3), MutationPending(0));
    });

    test('says there is more when the batch left pending mutations', () async {
      engine = SyncEngine(
        outbox: store,
        records: store,
        clock: clock,
        transport: transport,
        batchSize: 2,
      );
      await enqueue(1);
      await enqueue(2);
      await enqueue(3);

      final report = await engine.pushOnce();

      expect(report, const PushReport(accepted: 2, hasMorePending: true));
    });

    test('says there is no more when everything was sent', () async {
      await enqueue(1);
      await enqueue(2);

      final report = await engine.pushOnce();

      expect(report.hasMorePending, isFalse);
    });

    test('does not count a mutation that failed in the pass', () async {
      await enqueue(1);
      answerWith((m) => PushFailed(m.id, 'busy'));

      final report = await engine.pushOnce();

      expect(report.failed, 1);
      expect(report.hasMorePending, isFalse);
    });

    test('calling again while there is more sends the whole queue', () async {
      engine = SyncEngine(
        outbox: store,
        records: store,
        clock: clock,
        transport: transport,
        batchSize: 2,
      );
      for (var n = 1; n <= 5; n++) {
        await enqueue(n);
      }

      var passes = 0;
      PushReport report;
      do {
        report = await engine.pushOnce();
        passes++;
      } while (report.hasMorePending);

      expect(passes, 3);
      expect((await store.counts())[MutationStage.acked], 5);
    });

    test('records the reason of a rejection', () async {
      await enqueue(1);
      answerWith((m) => PushRejected(m.id, 'invalid'));

      final report = await engine.pushOnce();

      expect(await statusOf(1), MutationRejected('invalid'));
      expect(report, const PushReport(rejected: 1));
    });

    test('records a failure and says how long to wait', () async {
      await enqueue(1);
      answerWith((m) => PushFailed(m.id, 'busy'));

      final report = await engine.pushOnce();

      expect(await statusOf(1), MutationFailed(1, 'busy'));
      expect(
        report,
        const PushReport(failed: 1, retryAfter: Duration(seconds: 2)),
      );
    });

    test('waits as long as the backoff policy says', () async {
      engine = SyncEngine(
        outbox: store,
        records: store,
        clock: clock,
        transport: transport,
        backoff: BackoffPolicy(base: const Duration(milliseconds: 100)),
      );
      await enqueue(1);
      answerWith((m) => PushFailed(m.id, 'busy'));

      final report = await engine.pushOnce();

      expect(report.retryAfter, const Duration(milliseconds: 100));
    });

    test('handles a mixed batch one result at a time', () async {
      await enqueue(1);
      await enqueue(2);
      await enqueue(3);
      transport.onPush = (batch) async => [
        PushAccepted(mutationId(1)),
        PushRejected(mutationId(2), 'no'),
        PushFailed(mutationId(3), 'busy'),
      ];

      final report = await engine.pushOnce();

      expect(await statusOf(1), isA<MutationAcked>());
      expect(await statusOf(2), MutationRejected('no'));
      expect(await statusOf(3), MutationFailed(1, 'busy'));
      expect(
        report,
        const PushReport(
          accepted: 1,
          rejected: 1,
          failed: 1,
          retryAfter: Duration(seconds: 2),
        ),
      );
    });

    test('fails the whole batch when the call fails', () async {
      await enqueue(1);
      await enqueue(2);
      transport.onPush = (batch) async =>
          throw const TransportException('offline');

      final report = await engine.pushOnce();

      expect(await statusOf(1), MutationFailed(1, 'offline'));
      expect(await statusOf(2), MutationFailed(1, 'offline'));
      expect(report.failed, 2);
    });

    test('fails a mutation the server did not answer about', () async {
      await enqueue(1);
      transport.onPush = (batch) async => [];

      await engine.pushOnce();

      expect(await statusOf(1), MutationFailed(1, 'No answer from the server'));
    });

    test('ignores the answer about a mutation that was not sent', () async {
      await enqueue(1);
      transport.onPush = (batch) async => [
        PushAccepted(mutationId(1)),
        PushAccepted(mutationId(99)),
      ];

      final report = await engine.pushOnce();

      expect(report, const PushReport(accepted: 1));
      expect(await store.mutationOf(mutationId(99)), isNull);
    });

    test('marks the batch failed and rethrows an unexpected error', () async {
      await enqueue(1);
      transport.onPush = (batch) async => throw StateError('bug');

      await expectLater(engine.pushOnce(), throwsStateError);

      expect(await statusOf(1), isA<MutationFailed>());
    });

    test('replaces an empty reason or error with a default text', () async {
      await enqueue(1);
      await enqueue(2);
      transport.onPush = (batch) async => [
        PushRejected(mutationId(1), ''),
        PushFailed(mutationId(2), '   '),
      ];

      await engine.pushOnce();

      expect(await statusOf(1), MutationRejected('No reason given'));
      expect(await statusOf(2), MutationFailed(1, 'No error given'));
    });

    test('sends a failed mutation again in the next pass', () async {
      await enqueue(1);
      answerWith((m) => PushFailed(m.id, 'busy'));
      await engine.pushOnce();
      answerWith((m) => PushAccepted(m.id));

      await engine.pushOnce();

      expect(transport.pushed, hasLength(2));
      expect(await statusOf(1), isA<MutationAcked>());
    });

    test('stops sending a mutation that reached the attempt limit', () async {
      engine = SyncEngine(
        outbox: store,
        records: store,
        clock: clock,
        transport: transport,
        maxAttempts: 2,
      );
      await enqueue(1);
      answerWith((m) => PushFailed(m.id, 'busy'));

      await engine.pushOnce();
      await engine.pushOnce();
      await engine.pushOnce();

      expect(transport.pushed, hasLength(2));
      expect(await statusOf(1), MutationFailed(2, 'busy'));
    });

    test('waits for the mutation that failed the most', () async {
      await enqueue(1);
      answerWith((m) => PushFailed(m.id, 'busy'));
      await engine.pushOnce();
      await enqueue(2);

      final report = await engine.pushOnce();

      expect(await statusOf(1), MutationFailed(2, 'busy'));
      expect(await statusOf(2), MutationFailed(1, 'busy'));
      expect(
        report,
        const PushReport(failed: 2, retryAfter: Duration(seconds: 4)),
      );
    });
  });

  group('the clock in the sync state', () {
    test('pushOnce saves the last timestamp before sending', () async {
      clock.send();
      await enqueue(1);

      await engine.pushOnce();

      expect((await store.loadState()).lastHlc, clock.last);
    });

    test('pushOnce saves it even when there is nothing to send', () async {
      clock.send();

      await engine.pushOnce();

      expect((await store.loadState()).lastHlc, clock.last);
    });

    test('pushOnce leaves the cursor alone', () async {
      await store.saveState((await store.loadState()).copyWith(cursor: 'c1'));
      clock.send();

      await engine.pushOnce();

      final state = await store.loadState();
      expect(state.cursor, 'c1');
      expect(state.lastHlc, clock.last);
    });
  });

  test('rejects a batch size or attempt limit that is not positive', () {
    expect(
      () => SyncEngine(
        outbox: store,
        records: store,
        clock: clock,
        transport: transport,
        batchSize: 0,
      ),
      throwsArgumentError,
    );
    expect(
      () => SyncEngine(
        outbox: store,
        records: store,
        clock: clock,
        transport: transport,
        maxAttempts: 0,
      ),
      throwsArgumentError,
    );
  });
}
