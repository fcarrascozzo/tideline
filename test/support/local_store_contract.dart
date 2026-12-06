import 'package:test/test.dart';
import 'package:tideline/src/mutation/mutation_status.dart';
import 'package:tideline/src/store/local_store.dart';

import 'mutation_fixtures.dart';
import 'outbox_contract.dart';
import 'record_store_contract.dart';

/// Runs the tests every [LocalStore] must pass.
///
/// A [LocalStore] is an outbox and a record store, so it must pass both
/// contracts, plus the tests for what only it does: changing both together.
///
/// [create] builds an empty store for the device [nodeId].
void localStoreContract(
  String name,
  LocalStore Function(String nodeId) create,
) {
  group(name, () {
    outboxContract('as an Outbox', create);
    recordStoreContract('as a RecordStore', () => create('device_1'));

    group('as a LocalStore', () {
      late LocalStore store;

      setUp(() {
        store = create('device_1');
      });

      group('applyLocal', () {
        test('an upsert stores the payload as the current record', () async {
          await store.applyLocal(
            upsertMutation(1, payload: {'title': 'Buy milk'}),
          );

          expect(await store.recordOf('task', 't1'), {'title': 'Buy milk'});
        });

        test('a later upsert replaces the record', () async {
          await store.applyLocal(upsertMutation(1, payload: {'title': 'a'}));
          await store.applyLocal(upsertMutation(2, payload: {'title': 'b'}));

          expect(await store.recordOf('task', 't1'), {'title': 'b'});
        });

        test('a delete removes the record', () async {
          await store.applyLocal(upsertMutation(1));
          await store.applyLocal(deleteMutation(2));

          expect(await store.recordOf('task', 't1'), isNull);
        });

        test('keeps the same entityId apart in different entities', () async {
          await store.applyLocal(
            upsertMutation(1, entity: 'task', payload: {'a': 1}),
          );
          await store.applyLocal(
            upsertMutation(2, entity: 'note', payload: {'b': 2}),
          );

          expect(await store.recordOf('task', 't1'), {'a': 1});
          expect(await store.recordOf('note', 't1'), {'b': 2});
        });

        test('an upsert keeps the stamp of the mutation', () async {
          final mutation = upsertMutation(1);

          await store.applyLocal(mutation);

          expect(await store.hlcOf('task', 't1'), mutation.hlc);
        });

        test('an older upsert is queued but leaves the record alone', () async {
          await store.applyLocal(upsertMutation(2, payload: {'title': 'new'}));
          await store.applyLocal(upsertMutation(1, payload: {'title': 'old'}));

          expect(await store.recordOf('task', 't1'), {'title': 'new'});
          expect(await store.mutationOf(mutationId(1)), isNotNull);
        });

        test('an older delete does not remove a newer record', () async {
          await store.applyLocal(upsertMutation(2, payload: {'title': 'new'}));
          await store.applyLocal(deleteMutation(1));

          expect(await store.recordOf('task', 't1'), {'title': 'new'});
          expect(await store.mutationOf(mutationId(1)), isNotNull);
        });

        test('a delete keeps a tombstone that beats an older write', () async {
          final delete = deleteMutation(2);
          await store.applyLocal(delete);

          final accepted = await store.put('task', 't1', {
            'title': 'old',
          }, hlc: upsertMutation(1).hlc);

          expect(await store.hlcOf('task', 't1'), delete.hlc);
          expect(accepted, isFalse);
          expect(await store.recordOf('task', 't1'), isNull);
        });

        test('an upsert queues the mutation as pending', () async {
          await store.applyLocal(upsertMutation(1));

          expect(
            (await store.mutationOf(mutationId(1)))!.status,
            MutationPending(0),
          );
        });

        test('a delete queues the mutation as pending', () async {
          await store.applyLocal(deleteMutation(1));

          expect(
            (await store.mutationOf(mutationId(1)))!.status,
            MutationPending(0),
          );
        });

        test('applying the same mutation twice changes nothing', () async {
          final mutation = upsertMutation(1, payload: {'title': 'x'});

          await store.applyLocal(mutation);
          await store.applyLocal(mutation);

          expect(await store.recordOf('task', 't1'), {'title': 'x'});
          expect(await store.claimPending(limit: 10), hasLength(1));
        });

        test(
          'a replay of a claimed mutation neither requeues nor conflicts',
          () async {
            final mutation = upsertMutation(1);
            await store.applyLocal(mutation);
            await store.claimPending(limit: 10);

            await store.applyLocal(mutation);

            expect(
              (await store.mutationOf(mutationId(1)))!.status,
              MutationInFlight(0),
            );
            expect(await store.claimPending(limit: 10), isEmpty);
          },
        );

        test('the same id with different content is a conflict', () async {
          await store.applyLocal(upsertMutation(1, payload: {'title': 'x'}));

          await expectLater(
            store.applyLocal(upsertMutation(1, payload: {'title': 'other'})),
            throwsStateError,
          );
          expect(await store.recordOf('task', 't1'), {'title': 'x'});
        });

        test('rejects a mutation that is not pending', () async {
          final inFlight = upsertMutation(1).markInFlight();

          await expectLater(store.applyLocal(inFlight), throwsArgumentError);
          expect(await store.recordOf('task', 't1'), isNull);
        });
      });

      test('enqueue leaves the records alone', () async {
        await store.enqueue(upsertMutation(1, payload: {'title': 'Buy milk'}));

        expect(await store.recordOf('task', 't1'), isNull);
      });
    });
  });
}
