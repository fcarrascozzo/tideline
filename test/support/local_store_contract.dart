import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/mutation/mutation.dart';
import 'package:tideline/src/mutation/mutation_status.dart';
import 'package:tideline/src/store/local_store.dart';
import 'package:tideline/src/sync/sync_state.dart';

String _id(int n) => '018f3b7e-1c2d-7a4b-8c9d-${n.toString().padLeft(12, '0')}';

Mutation _upsert(
  int n, {
  String entity = 'task',
  String entityId = 't1',
  Map<String, Object?>? payload,
  int? counter,
}) => Mutation.upsert(
  id: _id(n),
  entity: entity,
  entityId: entityId,
  payload: payload ?? {'title': 'v$n'},
  hlc: Hlc(physicalMs: 1000, counter: counter ?? n, nodeId: 'device_1'),
);

Mutation _delete(int n, {String entity = 'task', String entityId = 't1'}) =>
    Mutation.delete(
      id: _id(n),
      entity: entity,
      entityId: entityId,
      hlc: Hlc(physicalMs: 1000, counter: n, nodeId: 'device_1'),
    );

/// Runs the tests every [LocalStore] must pass.
///
/// [create] builds an empty store for the device [nodeId].
void localStoreContract(
  String name,
  LocalStore Function(String nodeId) create,
) {
  group(name, () {
    late LocalStore store;

    setUp(() {
      store = create('device_1');
    });

    group('applyLocal and recordOf', () {
      test('an upsert stores the payload as the current record', () async {
        await store.applyLocal(_upsert(1, payload: {'title': 'Buy milk'}));

        expect(await store.recordOf('task', 't1'), {'title': 'Buy milk'});
      });

      test('recordOf is null when there is no record', () async {
        expect(await store.recordOf('task', 'missing'), isNull);
      });

      test('a later upsert replaces the record', () async {
        await store.applyLocal(_upsert(1, payload: {'title': 'first'}));
        await store.applyLocal(_upsert(2, payload: {'title': 'second'}));

        expect(await store.recordOf('task', 't1'), {'title': 'second'});
      });

      test('a delete removes the record', () async {
        await store.applyLocal(_upsert(1));
        await store.applyLocal(_delete(2));

        expect(await store.recordOf('task', 't1'), isNull);
      });

      test('keeps the same entityId apart in different entities', () async {
        await store.applyLocal(_upsert(1, entity: 'task', payload: {'a': 1}));
        await store.applyLocal(_upsert(2, entity: 'note', payload: {'b': 2}));

        expect(await store.recordOf('task', 't1'), {'a': 1});
        expect(await store.recordOf('note', 't1'), {'b': 2});
      });

      test('applying the same mutation twice changes nothing', () async {
        final mutation = _upsert(1, payload: {'title': 'x'});

        await store.applyLocal(mutation);
        await store.applyLocal(mutation);

        expect(await store.recordOf('task', 't1'), {'title': 'x'});
      });

      test('the same id with different content is a conflict', () async {
        await store.applyLocal(_upsert(1, payload: {'title': 'x'}));

        await expectLater(
          store.applyLocal(_upsert(1, payload: {'title': 'other'})),
          throwsStateError,
        );
        expect(await store.recordOf('task', 't1'), {'title': 'x'});
      });

      test('rejects a mutation that is not pending', () async {
        final inFlight = _upsert(1).markInFlight();

        await expectLater(store.applyLocal(inFlight), throwsArgumentError);
        expect(await store.recordOf('task', 't1'), isNull);
      });
    });

    group('claimPending', () {
      test('returns the oldest first, whatever the order of arrival', () async {
        await store.applyLocal(_upsert(3, entityId: 'c'));
        await store.applyLocal(_upsert(1, entityId: 'a'));
        await store.applyLocal(_upsert(2, entityId: 'b'));

        final claimed = await store.claimPending(limit: 10);

        expect(claimed.map((m) => m.id), [_id(1), _id(2), _id(3)]);
      });

      test(
        'breaks a tie between equal timestamps by the mutation id',
        () async {
          await store.applyLocal(_upsert(2, entityId: 'b', counter: 5));
          await store.applyLocal(_upsert(1, entityId: 'a', counter: 5));

          final claimed = await store.claimPending(limit: 10);

          expect(claimed.map((m) => m.id), [_id(1), _id(2)]);
        },
      );

      test(
        'respects the limit and leaves the rest for the next call',
        () async {
          await store.applyLocal(_upsert(1, entityId: 'a'));
          await store.applyLocal(_upsert(2, entityId: 'b'));
          await store.applyLocal(_upsert(3, entityId: 'c'));

          final first = await store.claimPending(limit: 2);
          final second = await store.claimPending(limit: 5);

          expect(first.map((m) => m.id), [_id(1), _id(2)]);
          expect(second.map((m) => m.id), [_id(3)]);
        },
      );

      test('returns the mutations already marked as in flight', () async {
        await store.applyLocal(_upsert(1));

        final claimed = await store.claimPending(limit: 10);

        expect(claimed.single.status, MutationInFlight(0));
        expect((await store.mutationOf(_id(1)))!.status, MutationInFlight(0));
      });

      test('never returns the same mutation twice', () async {
        await store.applyLocal(_upsert(1));

        await store.claimPending(limit: 10);

        expect(await store.claimPending(limit: 10), isEmpty);
      });

      test('returns nothing when there is nothing pending', () async {
        expect(await store.claimPending(limit: 10), isEmpty);
      });

      test('rejects a limit that is not positive', () async {
        await expectLater(store.claimPending(limit: 0), throwsArgumentError);
        await expectLater(store.claimPending(limit: -1), throwsArgumentError);
      });

      test(
        'a replay of a claimed mutation neither requeues nor conflicts',
        () async {
          final mutation = _upsert(1);
          await store.applyLocal(mutation);
          await store.claimPending(limit: 10);

          await store.applyLocal(mutation);

          expect((await store.mutationOf(_id(1)))!.status, MutationInFlight(0));
          expect(await store.claimPending(limit: 10), isEmpty);
        },
      );
    });

    group('mutationOf', () {
      test('returns the queued mutation', () async {
        final mutation = _upsert(1);
        await store.applyLocal(mutation);

        expect(await store.mutationOf(_id(1)), mutation);
      });

      test('is null for an id that was never applied', () async {
        expect(await store.mutationOf(_id(99)), isNull);
      });
    });

    group('markAcked', () {
      test('moves claimed mutations to acked', () async {
        await store.applyLocal(_upsert(1, entityId: 'a'));
        await store.applyLocal(_upsert(2, entityId: 'b'));
        await store.claimPending(limit: 10);

        await store.markAcked([_id(1), _id(2)]);

        expect((await store.mutationOf(_id(1)))!.status, isA<MutationAcked>());
        expect((await store.mutationOf(_id(2)))!.status, isA<MutationAcked>());
      });

      test('an acked mutation never comes back to the queue', () async {
        await store.applyLocal(_upsert(1));
        await store.claimPending(limit: 10);

        await store.markAcked([_id(1)]);

        expect(await store.claimPending(limit: 10), isEmpty);
      });

      test('throws for an id that was never applied', () async {
        await expectLater(store.markAcked([_id(99)]), throwsStateError);
      });

      test('throws for a mutation that is not in flight', () async {
        await store.applyLocal(_upsert(1));

        await expectLater(store.markAcked([_id(1)]), throwsStateError);
      });

      test('changes nothing when one of the ids is not valid', () async {
        await store.applyLocal(_upsert(1));
        await store.claimPending(limit: 10);

        await expectLater(store.markAcked([_id(1), _id(99)]), throwsStateError);

        expect((await store.mutationOf(_id(1)))!.status, MutationInFlight(0));
      });
    });

    group('markRejected', () {
      test('records the reason of the refusal', () async {
        await store.applyLocal(_upsert(1));
        await store.claimPending(limit: 10);

        await store.markRejected(_id(1), 'title is too long');

        expect(
          (await store.mutationOf(_id(1)))!.status,
          MutationRejected('title is too long'),
        );
        expect(await store.claimPending(limit: 10), isEmpty);
      });

      test('throws for an id that was never applied', () async {
        await expectLater(store.markRejected(_id(99), 'no'), throwsStateError);
      });

      test('throws for a mutation that is not in flight', () async {
        await store.applyLocal(_upsert(1));

        await expectLater(store.markRejected(_id(1), 'no'), throwsStateError);
      });
    });

    group('markFailed', () {
      test('records the error of the technical failure', () async {
        await store.applyLocal(_upsert(1));
        await store.claimPending(limit: 10);

        await store.markFailed(_id(1), 'timeout');

        expect(
          (await store.mutationOf(_id(1)))!.status,
          isA<MutationFailed>().having((s) => s.error, 'error', 'timeout'),
        );
      });

      test('counts the failed send as one attempt', () async {
        await store.applyLocal(_upsert(1));
        await store.claimPending(limit: 10);

        await store.markFailed(_id(1), 'timeout');

        expect(
          (await store.mutationOf(_id(1)))!.status,
          MutationFailed(1, 'timeout'),
        );
      });

      test('a failed mutation leaves the queue until requeued', () async {
        await store.applyLocal(_upsert(1));
        await store.claimPending(limit: 10);

        await store.markFailed(_id(1), 'timeout');

        expect(await store.claimPending(limit: 10), isEmpty);
      });

      test(
        'throws for an id that was never applied or not in flight',
        () async {
          await store.applyLocal(_upsert(1));

          await expectLater(store.markFailed(_id(99), 'x'), throwsStateError);
          await expectLater(store.markFailed(_id(1), 'x'), throwsStateError);
        },
      );
    });

    group('requeueOrphans', () {
      test('puts an in-flight mutation back with one more attempt', () async {
        await store.applyLocal(_upsert(1));
        await store.claimPending(limit: 10);

        await store.requeueOrphans();

        expect((await store.mutationOf(_id(1)))!.status, MutationPending(1));
        final claimed = await store.claimPending(limit: 10);
        expect(claimed.map((m) => m.id), [_id(1)]);
      });

      test('leaves pending, acked and failed mutations untouched', () async {
        await store.applyLocal(_upsert(1, entityId: 'a'));
        await store.applyLocal(_upsert(2, entityId: 'b'));
        await store.applyLocal(_upsert(3, entityId: 'c'));
        await store.claimPending(limit: 10);
        await store.markAcked([_id(1)]);
        await store.markFailed(_id(2), 'timeout');
        await store.applyLocal(_upsert(4, entityId: 'd'));

        await store.requeueOrphans();

        expect((await store.mutationOf(_id(1)))!.status, isA<MutationAcked>());
        expect((await store.mutationOf(_id(2)))!.status, isA<MutationFailed>());
        expect((await store.mutationOf(_id(3)))!.status, MutationPending(1));
        expect((await store.mutationOf(_id(4)))!.status, MutationPending(0));
      });

      test('does nothing when no mutation is in flight', () async {
        await store.applyLocal(_upsert(1));

        await store.requeueOrphans();

        expect((await store.mutationOf(_id(1)))!.status, MutationPending(0));
      });
    });

    group('loadState and saveState', () {
      test('a new store starts with the initial state of its node', () async {
        expect(await store.loadState(), SyncState.initial(nodeId: 'device_1'));
      });

      test('a saved state is what loadState returns', () async {
        final saved = SyncState.initial(nodeId: 'device_1').copyWith(
          cursor: 'cursor-1',
          lastHlc: Hlc(physicalMs: 2000, counter: 3, nodeId: 'device_1'),
        );

        await store.saveState(saved);

        expect(await store.loadState(), saved);
      });
    });

    group('enqueue', () {
      test('queues the mutation as pending without touching records', () async {
        await store.enqueue(_upsert(1, payload: {'title': 'Buy milk'}));

        expect((await store.mutationOf(_id(1)))!.status, MutationPending(0));
        expect(await store.recordOf('task', 't1'), isNull);
      });

      test('a replay with the same content does nothing', () async {
        await store.enqueue(_upsert(1));
        await store.enqueue(_upsert(1));

        expect(await store.claimPending(limit: 10), hasLength(1));
      });

      test('throws when the id was used with different content', () async {
        await store.enqueue(_upsert(1, payload: {'title': 'a'}));

        await expectLater(
          store.enqueue(_upsert(1, payload: {'title': 'b'})),
          throwsStateError,
        );
      });

      test('throws for a mutation that is not pending', () async {
        await expectLater(
          store.enqueue(_upsert(1).markInFlight()),
          throwsArgumentError,
        );
      });
    });

    group('put and remove', () {
      test('put stores the payload as the current record', () async {
        await store.put('task', 't1', {'title': 'Buy milk'});

        expect(await store.recordOf('task', 't1'), {'title': 'Buy milk'});
      });

      test('put copies the payload', () async {
        final payload = {'title': 'Buy milk'};
        await store.put('task', 't1', payload);

        payload['title'] = 'changed';

        expect(await store.recordOf('task', 't1'), {'title': 'Buy milk'});
      });

      test('put rejects a value that JSON cannot carry', () async {
        await expectLater(
          store.put('task', 't1', {'when': DateTime(2026)}),
          throwsArgumentError,
        );
        expect(await store.recordOf('task', 't1'), isNull);
      });

      test('remove deletes the record and ignores a missing one', () async {
        await store.put('task', 't1', {'title': 'Buy milk'});

        await store.remove('task', 't1');
        await store.remove('task', 'missing');

        expect(await store.recordOf('task', 't1'), isNull);
      });
    });
  });
}
