import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/mutation/mutation_stage.dart';
import 'package:tideline/src/mutation/mutation_status.dart';
import 'package:tideline/src/store/outbox.dart';
import 'package:tideline/src/sync/sync_state.dart';

import 'mutation_fixtures.dart';

/// Runs the tests every [Outbox] must pass.
///
/// [create] builds an empty outbox for the device [nodeId].
void outboxContract(String name, Outbox Function(String nodeId) create) {
  group(name, () {
    late Outbox outbox;

    setUp(() {
      outbox = create('device_1');
    });

    group('enqueue', () {
      test('queues the mutation as pending', () async {
        await outbox.enqueue(upsertMutation(1));

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationPending(0),
        );
      });

      test('a replay with the same content does nothing', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.enqueue(upsertMutation(1));

        expect(await outbox.claimPending(limit: 10), hasLength(1));
      });

      test(
        'a replay of a claimed mutation neither requeues nor conflicts',
        () async {
          final mutation = upsertMutation(1);
          await outbox.enqueue(mutation);
          await outbox.claimPending(limit: 10);

          await outbox.enqueue(mutation);

          expect(
            (await outbox.mutationOf(mutationId(1)))!.status,
            MutationInFlight(0),
          );
          expect(await outbox.claimPending(limit: 10), isEmpty);
        },
      );

      test('throws when the id was used with different content', () async {
        await outbox.enqueue(upsertMutation(1, payload: {'title': 'a'}));

        await expectLater(
          outbox.enqueue(upsertMutation(1, payload: {'title': 'b'})),
          throwsStateError,
        );
      });

      test('throws for a mutation that is not pending', () async {
        await expectLater(
          outbox.enqueue(upsertMutation(1).markInFlight()),
          throwsArgumentError,
        );
      });
    });

    group('claimPending', () {
      test('returns the oldest first, whatever the order of arrival', () async {
        await outbox.enqueue(upsertMutation(3, entityId: 'c'));
        await outbox.enqueue(upsertMutation(1, entityId: 'a'));
        await outbox.enqueue(upsertMutation(2, entityId: 'b'));

        final claimed = await outbox.claimPending(limit: 10);

        expect(claimed.map((m) => m.id), [
          mutationId(1),
          mutationId(2),
          mutationId(3),
        ]);
      });

      test(
        'breaks a tie between equal timestamps by the mutation id',
        () async {
          await outbox.enqueue(upsertMutation(2, entityId: 'b', counter: 5));
          await outbox.enqueue(upsertMutation(1, entityId: 'a', counter: 5));

          final claimed = await outbox.claimPending(limit: 10);

          expect(claimed.map((m) => m.id), [mutationId(1), mutationId(2)]);
        },
      );

      test(
        'respects the limit and leaves the rest for the next call',
        () async {
          await outbox.enqueue(upsertMutation(1, entityId: 'a'));
          await outbox.enqueue(upsertMutation(2, entityId: 'b'));
          await outbox.enqueue(upsertMutation(3, entityId: 'c'));

          final first = await outbox.claimPending(limit: 2);
          final second = await outbox.claimPending(limit: 5);

          expect(first.map((m) => m.id), [mutationId(1), mutationId(2)]);
          expect(second.map((m) => m.id), [mutationId(3)]);
        },
      );

      test('returns the mutations already marked as in flight', () async {
        await outbox.enqueue(upsertMutation(1));

        final claimed = await outbox.claimPending(limit: 10);

        expect(claimed.single.status, MutationInFlight(0));
        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationInFlight(0),
        );
      });

      test('never returns the same mutation twice', () async {
        await outbox.enqueue(upsertMutation(1));

        await outbox.claimPending(limit: 10);

        expect(await outbox.claimPending(limit: 10), isEmpty);
      });

      test('returns nothing when there is nothing pending', () async {
        expect(await outbox.claimPending(limit: 10), isEmpty);
      });

      test('rejects a limit that is not positive', () async {
        await expectLater(outbox.claimPending(limit: 0), throwsArgumentError);
        await expectLater(outbox.claimPending(limit: -1), throwsArgumentError);
      });
    });

    group('mutationOf', () {
      test('returns the queued mutation', () async {
        final mutation = upsertMutation(1);
        await outbox.enqueue(mutation);

        expect(await outbox.mutationOf(mutationId(1)), mutation);
      });

      test('is null for an id that was never queued', () async {
        expect(await outbox.mutationOf(mutationId(99)), isNull);
      });
    });

    group('mutationsIn', () {
      test('is empty when nothing was queued', () async {
        expect(await outbox.mutationsIn(MutationStage.values.toSet()), isEmpty);
      });

      test('returns only the mutations in the given stage', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.enqueue(upsertMutation(2));
        await outbox.claimPending(limit: 1);

        final pending = await outbox.mutationsIn({MutationStage.pending});
        final inFlight = await outbox.mutationsIn({MutationStage.inFlight});

        expect(pending.map((m) => m.id), [mutationId(2)]);
        expect(inFlight.map((m) => m.id), [mutationId(1)]);
        expect(inFlight.single.status, MutationInFlight(0));
      });

      test('joins several stages, oldest first', () async {
        for (final n in [3, 1, 2]) {
          await outbox.enqueue(upsertMutation(n));
        }
        await outbox.claimPending(limit: 2);

        final found = await outbox.mutationsIn({
          MutationStage.pending,
          MutationStage.inFlight,
        });

        expect(found.map((m) => m.id), [
          mutationId(1),
          mutationId(2),
          mutationId(3),
        ]);
      });

      test('breaks a timestamp tie by id', () async {
        await outbox.enqueue(upsertMutation(2, counter: 5));
        await outbox.enqueue(upsertMutation(1, counter: 5));

        final found = await outbox.mutationsIn({MutationStage.pending});

        expect(found.map((m) => m.id), [mutationId(1), mutationId(2)]);
      });

      test('is empty for an empty set of stages', () async {
        await outbox.enqueue(upsertMutation(1));

        expect(await outbox.mutationsIn({}), isEmpty);
      });

      test('follows a mutation as it changes stage', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 1);
        await outbox.markFailed(mutationId(1), 'boom');

        expect(await outbox.mutationsIn({MutationStage.pending}), isEmpty);
        expect(await outbox.mutationsIn({MutationStage.inFlight}), isEmpty);
        expect(
          (await outbox.mutationsIn({MutationStage.failed})).single.status,
          MutationFailed(1, 'boom'),
        );
      });

      test('returns a copy that does not change the store', () async {
        await outbox.enqueue(upsertMutation(1));

        final found = await outbox.mutationsIn({MutationStage.pending});
        found.clear();

        expect(await outbox.mutationsIn({MutationStage.pending}), hasLength(1));
      });
    });

    group('counts', () {
      test('has every stage at zero for an empty outbox', () async {
        expect(await outbox.counts(), {
          MutationStage.pending: 0,
          MutationStage.inFlight: 0,
          MutationStage.acked: 0,
          MutationStage.rejected: 0,
          MutationStage.failed: 0,
        });
      });

      test('counts the mutations in each stage', () async {
        for (var n = 1; n <= 5; n++) {
          await outbox.enqueue(upsertMutation(n));
        }
        await outbox.claimPending(limit: 4);
        await outbox.markAcked([mutationId(1)]);
        await outbox.markRejected(mutationId(2), 'invalid');
        await outbox.markFailed(mutationId(3), 'boom');

        expect(await outbox.counts(), {
          MutationStage.pending: 1,
          MutationStage.inFlight: 1,
          MutationStage.acked: 1,
          MutationStage.rejected: 1,
          MutationStage.failed: 1,
        });
      });

      test('cannot be changed by the caller', () async {
        final counts = await outbox.counts();

        expect(() => counts[MutationStage.pending] = 9, throwsUnsupportedError);
        expect((await outbox.counts())[MutationStage.pending], 0);
      });
    });

    group('markAcked', () {
      test('moves claimed mutations to acked', () async {
        await outbox.enqueue(upsertMutation(1, entityId: 'a'));
        await outbox.enqueue(upsertMutation(2, entityId: 'b'));
        await outbox.claimPending(limit: 10);

        await outbox.markAcked([mutationId(1), mutationId(2)]);

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          isA<MutationAcked>(),
        );
        expect(
          (await outbox.mutationOf(mutationId(2)))!.status,
          isA<MutationAcked>(),
        );
      });

      test('an acked mutation never comes back to the queue', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 10);

        await outbox.markAcked([mutationId(1)]);

        expect(await outbox.claimPending(limit: 10), isEmpty);
      });

      test('throws for an id that was never queued', () async {
        await expectLater(outbox.markAcked([mutationId(99)]), throwsStateError);
      });

      test('throws for a mutation that is not in flight', () async {
        await outbox.enqueue(upsertMutation(1));

        await expectLater(outbox.markAcked([mutationId(1)]), throwsStateError);
      });

      test('changes nothing when one of the ids is not valid', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 10);

        await expectLater(
          outbox.markAcked([mutationId(1), mutationId(99)]),
          throwsStateError,
        );

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationInFlight(0),
        );
      });
    });

    group('markRejected', () {
      test('records the reason of the refusal', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 10);

        await outbox.markRejected(mutationId(1), 'title is too long');

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationRejected('title is too long'),
        );
        expect(await outbox.claimPending(limit: 10), isEmpty);
      });

      test('throws for an id that was never queued', () async {
        await expectLater(
          outbox.markRejected(mutationId(99), 'no'),
          throwsStateError,
        );
      });

      test('throws for a mutation that is not in flight', () async {
        await outbox.enqueue(upsertMutation(1));

        await expectLater(
          outbox.markRejected(mutationId(1), 'no'),
          throwsStateError,
        );
      });
    });

    group('markFailed', () {
      test('records the error of the technical failure', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 10);

        await outbox.markFailed(mutationId(1), 'timeout');

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          isA<MutationFailed>().having((s) => s.error, 'error', 'timeout'),
        );
      });

      test('counts the failed send as one attempt', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 10);

        await outbox.markFailed(mutationId(1), 'timeout');

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationFailed(1, 'timeout'),
        );
      });

      test('a failed mutation leaves the queue until requeued', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 10);

        await outbox.markFailed(mutationId(1), 'timeout');

        expect(await outbox.claimPending(limit: 10), isEmpty);
      });

      test('throws for an id that was never queued or not in flight', () async {
        await outbox.enqueue(upsertMutation(1));

        await expectLater(
          outbox.markFailed(mutationId(99), 'x'),
          throwsStateError,
        );
        await expectLater(
          outbox.markFailed(mutationId(1), 'x'),
          throwsStateError,
        );
      });
    });

    group('requeueOrphans', () {
      test('puts an in-flight mutation back with one more attempt', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 10);

        await outbox.requeueOrphans(maxAttempts: 5);

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationPending(1),
        );
        final claimed = await outbox.claimPending(limit: 10);
        expect(claimed.map((m) => m.id), [mutationId(1)]);
      });

      test('leaves pending, acked and failed mutations untouched', () async {
        await outbox.enqueue(upsertMutation(1, entityId: 'a'));
        await outbox.enqueue(upsertMutation(2, entityId: 'b'));
        await outbox.enqueue(upsertMutation(3, entityId: 'c'));
        await outbox.claimPending(limit: 10);
        await outbox.markAcked([mutationId(1)]);
        await outbox.markFailed(mutationId(2), 'timeout');
        await outbox.enqueue(upsertMutation(4, entityId: 'd'));

        await outbox.requeueOrphans(maxAttempts: 5);

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          isA<MutationAcked>(),
        );
        expect(
          (await outbox.mutationOf(mutationId(2)))!.status,
          isA<MutationFailed>(),
        );
        expect(
          (await outbox.mutationOf(mutationId(3)))!.status,
          MutationPending(1),
        );
        expect(
          (await outbox.mutationOf(mutationId(4)))!.status,
          MutationPending(0),
        );
      });

      test('does nothing when no mutation is in flight', () async {
        await outbox.enqueue(upsertMutation(1));

        await outbox.requeueOrphans(maxAttempts: 5);

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationPending(0),
        );
      });

      test('fails an orphan that reached the attempt limit', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 10);

        await outbox.requeueOrphans(maxAttempts: 1);

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationFailed(1, 'Interrupted before the server answered'),
        );
        expect(await outbox.claimPending(limit: 10), isEmpty);
      });

      test('rejects a limit that is not positive', () async {
        await expectLater(
          outbox.requeueOrphans(maxAttempts: 0),
          throwsArgumentError,
        );
        await expectLater(
          outbox.requeueOrphans(maxAttempts: -1),
          throwsArgumentError,
        );
      });
    });

    group('requeue', () {
      test('puts a failed mutation back with the attempts reset', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 1);
        await outbox.markFailed(mutationId(1), 'timeout');

        await outbox.requeue(mutationId(1));

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationPending(0),
        );
      });

      test('lets claimPending take the mutation again', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 1);
        await outbox.markFailed(mutationId(1), 'timeout');

        await outbox.requeue(mutationId(1));

        expect((await outbox.claimPending(limit: 10)).map((m) => m.id), [
          mutationId(1),
        ]);
      });

      test('brings back a mutation that reached the limit', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 1);
        await outbox.markFailed(mutationId(1), 'timeout');
        await outbox.requeueFailed(maxAttempts: 1);
        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationFailed(1, 'timeout'),
        );

        await outbox.requeue(mutationId(1));

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationPending(0),
        );
      });

      test('moves the mutation from the failed to the pending stage', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 1);
        await outbox.markFailed(mutationId(1), 'timeout');

        await outbox.requeue(mutationId(1));

        final counts = await outbox.counts();
        expect(counts[MutationStage.failed], 0);
        expect(counts[MutationStage.pending], 1);
      });

      test('throws for an id that was never queued', () async {
        await expectLater(outbox.requeue(mutationId(9)), throwsStateError);
      });

      test(
        'throws and changes nothing when the mutation is not failed',
        () async {
          await outbox.enqueue(upsertMutation(1, entityId: 'a'));
          await outbox.enqueue(upsertMutation(2, entityId: 'b'));
          await outbox.enqueue(upsertMutation(3, entityId: 'c'));
          await outbox.claimPending(limit: 10);
          await outbox.markAcked([mutationId(1)]);
          await outbox.markRejected(mutationId(2), 'no');
          await outbox.enqueue(upsertMutation(4, entityId: 'd'));

          for (final n in [1, 2, 3, 4]) {
            await expectLater(outbox.requeue(mutationId(n)), throwsStateError);
          }

          expect(
            (await outbox.mutationOf(mutationId(1)))!.status,
            isA<MutationAcked>(),
          );
          expect(
            (await outbox.mutationOf(mutationId(2)))!.status,
            MutationRejected('no'),
          );
          expect(
            (await outbox.mutationOf(mutationId(3)))!.status,
            MutationInFlight(0),
          );
          expect(
            (await outbox.mutationOf(mutationId(4)))!.status,
            MutationPending(0),
          );
        },
      );
    });

    group('purgeAcked', () {
      test('returns zero when nothing is acked', () async {
        expect(await outbox.purgeAcked(), 0);

        await outbox.enqueue(upsertMutation(1));

        expect(await outbox.purgeAcked(), 0);
        expect(await outbox.mutationOf(mutationId(1)), isNotNull);
      });

      test('removes only the acked mutations and counts them', () async {
        for (var n = 1; n <= 5; n++) {
          await outbox.enqueue(upsertMutation(n, entityId: 'e$n'));
        }
        await outbox.claimPending(limit: 4);
        await outbox.markAcked([mutationId(1), mutationId(2)]);
        await outbox.markRejected(mutationId(3), 'no');
        await outbox.markFailed(mutationId(4), 'timeout');

        expect(await outbox.purgeAcked(), 2);

        expect(await outbox.mutationOf(mutationId(1)), isNull);
        expect(await outbox.mutationOf(mutationId(2)), isNull);
        expect(
          (await outbox.mutationOf(mutationId(3)))!.status,
          MutationRejected('no'),
        );
        expect(
          (await outbox.mutationOf(mutationId(4)))!.status,
          MutationFailed(1, 'timeout'),
        );
        expect(
          (await outbox.mutationOf(mutationId(5)))!.status,
          MutationPending(0),
        );
      });

      test('leaves no acked mutation in the counts', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 1);
        await outbox.markAcked([mutationId(1)]);

        await outbox.purgeAcked();

        final counts = await outbox.counts();
        expect(counts[MutationStage.acked], 0);
        expect(counts.values.fold<int>(0, (a, b) => a + b), 0);
      });

      test('returns zero when called twice in a row', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 1);
        await outbox.markAcked([mutationId(1)]);

        expect(await outbox.purgeAcked(), 1);
        expect(await outbox.purgeAcked(), 0);
      });

      test('lets claimPending keep working on what is left', () async {
        await outbox.enqueue(upsertMutation(1, entityId: 'a'));
        await outbox.enqueue(upsertMutation(2, entityId: 'b'));
        await outbox.claimPending(limit: 1);
        await outbox.markAcked([mutationId(1)]);

        await outbox.purgeAcked();

        expect((await outbox.claimPending(limit: 10)).map((m) => m.id), [
          mutationId(2),
        ]);
      });

      test('lets the same id be queued again as pending', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 1);
        await outbox.markAcked([mutationId(1)]);
        await outbox.purgeAcked();

        await outbox.enqueue(upsertMutation(1));

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationPending(0),
        );
      });
    });

    group('discard', () {
      test('removes a rejected mutation', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 1);
        await outbox.markRejected(mutationId(1), 'no');

        await outbox.discard(mutationId(1));

        expect(await outbox.mutationOf(mutationId(1)), isNull);
        expect((await outbox.counts())[MutationStage.rejected], 0);
      });

      test('removes a failed mutation, even one at the limit', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 1);
        await outbox.markFailed(mutationId(1), 'timeout');
        await outbox.requeueFailed(maxAttempts: 1);

        await outbox.discard(mutationId(1));

        expect(await outbox.mutationOf(mutationId(1)), isNull);
        expect((await outbox.counts())[MutationStage.failed], 0);
      });

      test('leaves the other mutations alone', () async {
        await outbox.enqueue(upsertMutation(1, entityId: 'a'));
        await outbox.enqueue(upsertMutation(2, entityId: 'b'));
        await outbox.enqueue(upsertMutation(3, entityId: 'c'));
        await outbox.claimPending(limit: 2);
        await outbox.markRejected(mutationId(1), 'no');
        await outbox.markFailed(mutationId(2), 'timeout');

        await outbox.discard(mutationId(1));

        expect(
          (await outbox.mutationOf(mutationId(2)))!.status,
          MutationFailed(1, 'timeout'),
        );
        expect(
          (await outbox.mutationOf(mutationId(3)))!.status,
          MutationPending(0),
        );
      });

      test('throws for an id that was never queued', () async {
        await expectLater(outbox.discard(mutationId(9)), throwsStateError);
      });

      test(
        'throws and changes nothing when the mutation is not stuck',
        () async {
          await outbox.enqueue(upsertMutation(1, entityId: 'a'));
          await outbox.enqueue(upsertMutation(2, entityId: 'b'));
          await outbox.claimPending(limit: 2);
          await outbox.markAcked([mutationId(1)]);
          await outbox.enqueue(upsertMutation(3, entityId: 'c'));

          for (final n in [1, 2, 3]) {
            await expectLater(outbox.discard(mutationId(n)), throwsStateError);
          }

          expect(
            (await outbox.mutationOf(mutationId(1)))!.status,
            isA<MutationAcked>(),
          );
          expect(
            (await outbox.mutationOf(mutationId(2)))!.status,
            MutationInFlight(0),
          );
          expect(
            (await outbox.mutationOf(mutationId(3)))!.status,
            MutationPending(0),
          );
        },
      );
    });

    group('requeueFailed', () {
      test('puts a failed mutation back with the attempts kept', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 10);
        await outbox.markFailed(mutationId(1), 'timeout');

        await outbox.requeueFailed(maxAttempts: 3);

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationPending(1),
        );
        final claimed = await outbox.claimPending(limit: 10);
        expect(claimed.single.status, MutationInFlight(1));
      });

      test('leaves a mutation that reached the limit failed', () async {
        await outbox.enqueue(upsertMutation(1));
        await outbox.claimPending(limit: 10);
        await outbox.markFailed(mutationId(1), 'timeout');
        await outbox.requeueFailed(maxAttempts: 2);
        await outbox.claimPending(limit: 10);
        await outbox.markFailed(mutationId(1), 'timeout');

        await outbox.requeueFailed(maxAttempts: 2);

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationFailed(2, 'timeout'),
        );
        expect(await outbox.claimPending(limit: 10), isEmpty);
      });

      test('leaves every other status untouched', () async {
        await outbox.enqueue(upsertMutation(1, entityId: 'a'));
        await outbox.enqueue(upsertMutation(2, entityId: 'b'));
        await outbox.enqueue(upsertMutation(3, entityId: 'c'));
        await outbox.claimPending(limit: 10);
        await outbox.markAcked([mutationId(1)]);
        await outbox.markRejected(mutationId(2), 'no');
        await outbox.enqueue(upsertMutation(4, entityId: 'd'));

        await outbox.requeueFailed(maxAttempts: 3);

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          isA<MutationAcked>(),
        );
        expect(
          (await outbox.mutationOf(mutationId(2)))!.status,
          MutationRejected('no'),
        );
        expect(
          (await outbox.mutationOf(mutationId(3)))!.status,
          MutationInFlight(0),
        );
        expect(
          (await outbox.mutationOf(mutationId(4)))!.status,
          MutationPending(0),
        );
      });

      test('does nothing when no mutation failed', () async {
        await outbox.enqueue(upsertMutation(1));

        await outbox.requeueFailed(maxAttempts: 3);

        expect(
          (await outbox.mutationOf(mutationId(1)))!.status,
          MutationPending(0),
        );
      });

      test('rejects a limit that is not positive', () async {
        await expectLater(
          outbox.requeueFailed(maxAttempts: 0),
          throwsArgumentError,
        );
        await expectLater(
          outbox.requeueFailed(maxAttempts: -1),
          throwsArgumentError,
        );
      });
    });

    group('loadState and saveState', () {
      test('a new outbox starts with the initial state of its node', () async {
        expect(await outbox.loadState(), SyncState.initial(nodeId: 'device_1'));
      });

      test('a saved state is what loadState returns', () async {
        final saved = SyncState.initial(nodeId: 'device_1').copyWith(
          cursor: 'cursor-1',
          lastHlc: Hlc(physicalMs: 2000, counter: 3, nodeId: 'device_1'),
        );

        await outbox.saveState(saved);

        expect(await outbox.loadState(), saved);
      });

      test('rejects a state that belongs to another node', () async {
        await expectLater(
          outbox.saveState(SyncState.initial(nodeId: 'device_2')),
          throwsArgumentError,
        );

        expect(await outbox.loadState(), SyncState.initial(nodeId: 'device_1'));
      });
    });
  });
}
