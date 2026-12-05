import 'package:test/test.dart';
import 'package:tideline/src/store/record_store.dart';

/// Runs the tests every [RecordStore] must pass.
///
/// [create] builds an empty store.
void recordStoreContract(String name, RecordStore Function() create) {
  group(name, () {
    late RecordStore store;

    setUp(() {
      store = create();
    });

    test('recordOf is null when there is no record', () async {
      expect(await store.recordOf('task', 'missing'), isNull);
    });

    test('put stores the payload as the current record', () async {
      await store.put('task', 't1', {'title': 'Buy milk'});

      expect(await store.recordOf('task', 't1'), {'title': 'Buy milk'});
    });

    test('a later put replaces the record', () async {
      await store.put('task', 't1', {'title': 'first'});
      await store.put('task', 't1', {'title': 'second'});

      expect(await store.recordOf('task', 't1'), {'title': 'second'});
    });

    test('keeps the same entityId apart in different entities', () async {
      await store.put('task', 't1', {'a': 1});
      await store.put('note', 't1', {'b': 2});

      expect(await store.recordOf('task', 't1'), {'a': 1});
      expect(await store.recordOf('note', 't1'), {'b': 2});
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
}
