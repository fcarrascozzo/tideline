import 'package:test/test.dart';
import 'package:tideline/testing.dart';
import 'package:tideline/tideline.dart';

import '../support/mutation_fixtures.dart';

void main() {
  SimulatedNetwork networkWith(FaultPlan plan) => SimulatedNetwork(
    seed: 1,
    plan: plan,
    startMs: 0,
    minLatencyMs: 5,
    maxLatencyMs: 5,
  );

  final failsWithTransportException = throwsA(isA<TransportException>());

  group('push', () {
    test('without faults the server handles it and answers', () async {
      final network = networkWith(FaultPlan.none);
      final transport = SimulatedTransport(network);

      final results = await transport.push([
        upsertMutation(1, entityId: 'a'),
        upsertMutation(2, entityId: 'b'),
      ]);

      expect(results, [
        PushAccepted(mutationId(1)),
        PushAccepted(mutationId(2)),
      ]);
      expect(network.server.recordOf('task', 'a'), isNotNull);
      expect(network.server.recordOf('task', 'b'), isNotNull);
    });

    test('every call spends latency', () async {
      final network = SimulatedNetwork(
        seed: 1,
        startMs: 0,
        minLatencyMs: 10,
        maxLatencyMs: 10,
      );

      await SimulatedTransport(network).push([upsertMutation(1)]);

      expect(network.nowMs(), 10);
    });

    test('a lost request never reaches the server', () async {
      final network = networkWith(FaultPlan(dropRequest: 1));
      final transport = SimulatedTransport(network);

      await expectLater(
        transport.push([upsertMutation(1)]),
        failsWithTransportException,
      );

      expect(network.server.recordOf('task', 't1'), isNull);
      expect(network.server.changeCount, 0);
    });

    test('a lost answer still leaves the server with the change', () async {
      final network = networkWith(FaultPlan(dropResponse: 1));
      final transport = SimulatedTransport(network);

      await expectLater(
        transport.push([
          upsertMutation(1, payload: {'title': 'x'}),
        ]),
        failsWithTransportException,
      );

      expect(network.server.recordOf('task', 't1'), {'title': 'x'});
    });

    test('sending again after a lost answer is applied once', () async {
      final network = networkWith(FaultPlan(dropResponse: 1));
      final transport = SimulatedTransport(network);
      final mutation = upsertMutation(1);
      await expectLater(
        transport.push([mutation]),
        failsWithTransportException,
      );
      network.plan = FaultPlan.none;

      final results = await transport.push([mutation]);

      expect(results, [PushAccepted(mutationId(1))]);
      expect(network.server.changeCount, 1);
    });

    test('a duplicated request is applied once and answered once', () async {
      final network = networkWith(FaultPlan(duplicate: 1));
      final transport = SimulatedTransport(network);

      final results = await transport.push([
        upsertMutation(1, entityId: 'a'),
        upsertMutation(2, entityId: 'b'),
      ]);

      expect(results, [
        PushAccepted(mutationId(1)),
        PushAccepted(mutationId(2)),
      ]);
      expect(network.server.changeCount, 2);
    });

    test('a delayed request fails now and reaches the server later', () async {
      final network = networkWith(FaultPlan(delay: 1));
      final transport = SimulatedTransport(network);

      await expectLater(
        transport.push([upsertMutation(1)]),
        failsWithTransportException,
      );

      expect(network.server.recordOf('task', 't1'), isNull);
      expect(network.heldCount, 1);

      network.deliverAll();

      expect(network.server.recordOf('task', 't1'), isNotNull);
    });

    test(
      'a delayed request arrives once the maximum delay has passed',
      () async {
        final network = networkWith(
          FaultPlan(delay: 1, maxDelay: const Duration(seconds: 5)),
        );
        final transport = SimulatedTransport(network);
        await expectLater(
          transport.push([upsertMutation(1)]),
          failsWithTransportException,
        );

        network.advance(const Duration(seconds: 5));

        expect(network.server.recordOf('task', 't1'), isNotNull);
        expect(network.heldCount, 0);
      },
    );

    test('a delayed old request does not undo a newer write', () async {
      final network = networkWith(FaultPlan(delay: 1));
      final transport = SimulatedTransport(network);
      await expectLater(
        transport.push([
          upsertMutation(1, payload: {'title': 'old'}),
        ]),
        failsWithTransportException,
      );
      network.plan = FaultPlan.none;
      await transport.push([
        upsertMutation(2, payload: {'title': 'new'}),
      ]);

      network.deliverAll();

      expect(network.server.recordOf('task', 't1'), {'title': 'new'});
      expect(network.server.changeCount, 1);
    });

    test('a delayed request keeps the batch it was sent with', () async {
      final network = networkWith(FaultPlan(delay: 1));
      final transport = SimulatedTransport(network);
      final batch = [upsertMutation(1)];
      await expectLater(transport.push(batch), failsWithTransportException);

      batch.clear();
      network.deliverAll();

      expect(network.server.recordOf('task', 't1'), isNotNull);
    });

    test(
      'a held request that became due arrives before the next call',
      () async {
        final network = networkWith(
          FaultPlan(delay: 1, maxDelay: const Duration(milliseconds: 1)),
        );
        final transport = SimulatedTransport(network);
        await expectLater(
          transport.push([upsertMutation(1, entityId: 'a')]),
          failsWithTransportException,
        );
        network.plan = FaultPlan.none;

        await transport.push([upsertMutation(2, entityId: 'b')]);

        expect(network.server.recordOf('task', 'a'), isNotNull);
      },
    );
  });

  group('pull', () {
    test('without faults it returns the page of the server', () async {
      final network = networkWith(FaultPlan.none);
      network.server.push([upsertMutation(1)]);

      final page = await SimulatedTransport(network).pull(limit: 10);

      expect(page.changes, hasLength(1));
      expect(page.nextCursor, '1');
    });

    test('a lost request fails the call', () async {
      final network = networkWith(FaultPlan(dropRequest: 1));

      await expectLater(
        SimulatedTransport(network).pull(limit: 10),
        failsWithTransportException,
      );
    });

    test('a lost answer fails the call', () async {
      final network = networkWith(FaultPlan(dropResponse: 1));

      await expectLater(
        SimulatedTransport(network).pull(limit: 10),
        failsWithTransportException,
      );
    });

    test('a delay fails the call', () async {
      final network = networkWith(FaultPlan(delay: 1));

      await expectLater(
        SimulatedTransport(network).pull(limit: 10),
        failsWithTransportException,
      );
      expect(network.heldCount, 0);
    });

    test('a duplicate lets the call through', () async {
      final network = networkWith(FaultPlan(duplicate: 1));
      network.server.push([upsertMutation(1)]);

      final page = await SimulatedTransport(network).pull(limit: 10);

      expect(page.changes, hasLength(1));
    });
  });

  test('the same seed gives the same outcomes', () async {
    Future<({List<bool> outcomes, int changes, int time})> run(int seed) async {
      final network = SimulatedNetwork(
        seed: seed,
        plan: FaultPlan(
          dropRequest: 0.2,
          dropResponse: 0.2,
          duplicate: 0.2,
          delay: 0.2,
        ),
      );
      final transport = SimulatedTransport(network);
      final outcomes = <bool>[];

      for (var n = 1; n <= 40; n++) {
        try {
          await transport.push([upsertMutation(n, entityId: 'r$n')]);
          outcomes.add(true);
        } on TransportException {
          outcomes.add(false);
        }
      }
      network.deliverAll();

      return (
        outcomes: outcomes,
        changes: network.server.changeCount,
        time: network.nowMs(),
      );
    }

    final first = await run(1);
    final again = await run(1);

    expect(again.outcomes, first.outcomes);
    expect(again.changes, first.changes);
    expect(again.time, first.time);
    expect(first.outcomes, contains(false));
  });
}
