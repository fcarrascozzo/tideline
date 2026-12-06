import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/store/record_store.dart';

/// Runs the tests every [RecordStore] must pass.
///
/// [create] builds an empty store that keeps the last writer.
void recordStoreContract(String name, RecordStore Function() create) {
  group(name, () {
    late RecordStore store;

    setUp(() {
      store = create();
    });

    /// A stamp that is later when [n] is higher.
    Hlc stamp(int n) => Hlc(physicalMs: 1000, counter: n, nodeId: 'device_1');

    test('recordOf is null when there is no record', () async {
      expect(await store.recordOf('task', 'missing'), isNull);
    });

    test('hlcOf is null when the record was never written', () async {
      expect(await store.hlcOf('task', 'missing'), isNull);
    });

    test('put stores the payload and its stamp', () async {
      final accepted = await store.put('task', 't1', {
        'title': 'Buy milk',
      }, hlc: stamp(1));

      expect(accepted, isTrue);
      expect(await store.recordOf('task', 't1'), {'title': 'Buy milk'});
      expect(await store.hlcOf('task', 't1'), stamp(1));
    });

    test('a later put replaces the record', () async {
      await store.put('task', 't1', {'title': 'first'}, hlc: stamp(1));
      final accepted = await store.put('task', 't1', {
        'title': 'second',
      }, hlc: stamp(2));

      expect(accepted, isTrue);
      expect(await store.recordOf('task', 't1'), {'title': 'second'});
      expect(await store.hlcOf('task', 't1'), stamp(2));
    });

    test('an older put is refused and changes nothing', () async {
      await store.put('task', 't1', {'title': 'new'}, hlc: stamp(2));
      final accepted = await store.put('task', 't1', {
        'title': 'old',
      }, hlc: stamp(1));

      expect(accepted, isFalse);
      expect(await store.recordOf('task', 't1'), {'title': 'new'});
      expect(await store.hlcOf('task', 't1'), stamp(2));
    });

    test('a put with the same stamp is refused', () async {
      await store.put('task', 't1', {'title': 'first'}, hlc: stamp(1));
      final accepted = await store.put('task', 't1', {
        'title': 'again',
      }, hlc: stamp(1));

      expect(accepted, isFalse);
      expect(await store.recordOf('task', 't1'), {'title': 'first'});
    });

    test('keeps the same entityId apart in different entities', () async {
      await store.put('task', 't1', {'a': 1}, hlc: stamp(1));
      await store.put('note', 't1', {'b': 2}, hlc: stamp(1));

      expect(await store.recordOf('task', 't1'), {'a': 1});
      expect(await store.recordOf('note', 't1'), {'b': 2});
    });

    test('put copies the payload', () async {
      final payload = {'title': 'Buy milk'};
      await store.put('task', 't1', payload, hlc: stamp(1));

      payload['title'] = 'changed';

      expect(await store.recordOf('task', 't1'), {'title': 'Buy milk'});
    });

    test('put rejects a value that JSON cannot carry', () async {
      await expectLater(
        store.put('task', 't1', {'when': DateTime(2026)}, hlc: stamp(1)),
        throwsArgumentError,
      );
      expect(await store.recordOf('task', 't1'), isNull);
      expect(await store.hlcOf('task', 't1'), isNull);
    });

    test('remove deletes the record and keeps the stamp', () async {
      await store.put('task', 't1', {'title': 'Buy milk'}, hlc: stamp(1));

      final accepted = await store.remove('task', 't1', hlc: stamp(2));

      expect(accepted, isTrue);
      expect(await store.recordOf('task', 't1'), isNull);
      expect(await store.hlcOf('task', 't1'), stamp(2));
    });

    test('remove keeps a tombstone even when there was no record', () async {
      final accepted = await store.remove('task', 'missing', hlc: stamp(1));

      expect(accepted, isTrue);
      expect(await store.recordOf('task', 'missing'), isNull);
      expect(await store.hlcOf('task', 'missing'), stamp(1));
    });

    test('an older remove is refused and the record stays', () async {
      await store.put('task', 't1', {'title': 'new'}, hlc: stamp(2));

      final accepted = await store.remove('task', 't1', hlc: stamp(1));

      expect(accepted, isFalse);
      expect(await store.recordOf('task', 't1'), {'title': 'new'});
    });

    test('an older put loses against a tombstone', () async {
      await store.remove('task', 't1', hlc: stamp(2));

      final accepted = await store.put('task', 't1', {
        'title': 'old',
      }, hlc: stamp(1));

      expect(accepted, isFalse);
      expect(await store.recordOf('task', 't1'), isNull);
    });

    test('a newer put brings a deleted record back', () async {
      await store.remove('task', 't1', hlc: stamp(1));

      final accepted = await store.put('task', 't1', {
        'title': 'back',
      }, hlc: stamp(2));

      expect(accepted, isTrue);
      expect(await store.recordOf('task', 't1'), {'title': 'back'});
    });
  });
}
