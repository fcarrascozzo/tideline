import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/mutation/mutation.dart';
import 'package:tideline/src/store/local_store.dart';

String _id(int n) => '018f3b7e-1c2d-7a4b-8c9d-${n.toString().padLeft(12, '0')}';

Mutation _upsert(
  int n, {
  String entity = 'task',
  String entityId = 't1',
  Map<String, Object?>? payload,
}) => Mutation.upsert(
  id: _id(n),
  entity: entity,
  entityId: entityId,
  payload: payload ?? {'title': 'v$n'},
  hlc: Hlc(physicalMs: 1000, counter: n, nodeId: 'device_1'),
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
  });
}
