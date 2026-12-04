import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/mutation/mutation.dart';
import 'package:tideline/src/mutation/mutation_status.dart';
import 'package:tideline/src/store/local_store.dart';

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
  });
}
