import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/mutation/mutation.dart';
import 'package:tideline/src/mutation/mutation_status.dart';

const _id = '018f3b7e-1c2d-7a4b-8c9d-0123456789ab';

Hlc _hlc() => Hlc(physicalMs: 1000, counter: 0, nodeId: 'a');

Mutation _upsert({
  String id = _id,
  String entity = 'task',
  String entityId = 't1',
  Map<String, Object?>? payload,
}) => Mutation.upsert(
  id: id,
  entity: entity,
  entityId: entityId,
  payload: payload ?? {'title': 'x'},
  hlc: _hlc(),
);

void main() {
  group('Mutation.upsert', () {
    test('starts pending with zero attempts', () {
      final mutation = _upsert();

      expect(mutation.op, MutationOp.upsert);
      expect(mutation.status, MutationPending(0));
      expect(mutation.payload, {'title': 'x'});
      expect(mutation.hlc, _hlc());
    });

    test('keeps a copy of the payload that cannot be changed', () {
      final source = {'title': 'x'};
      final mutation = _upsert(payload: source);

      source['title'] = 'changed';

      expect(mutation.payload, {'title': 'x'});
      expect(() => mutation.payload!['a'] = 1, throwsUnsupportedError);
    });
  });

  group('Mutation.delete', () {
    test('has no payload and starts pending', () {
      final mutation = Mutation.delete(
        id: _id,
        entity: 'task',
        entityId: 't1',
        hlc: _hlc(),
      );

      expect(mutation.op, MutationOp.delete);
      expect(mutation.payload, isNull);
      expect(mutation.status, MutationPending(0));
    });
  });

  group('validation', () {
    test('rejects an id that is not a UUID', () {
      expect(() => _upsert(id: 'abc'), throwsArgumentError);
      expect(() => _upsert(id: ''), throwsArgumentError);
    });

    test('rejects an invalid entity name', () {
      expect(() => _upsert(entity: ''), throwsArgumentError);
      expect(() => _upsert(entity: 'Task'), throwsArgumentError);
      expect(() => _upsert(entity: '1task'), throwsArgumentError);
      expect(() => _upsert(entity: 'my-task'), throwsArgumentError);
      expect(() => _upsert(entity: 'a' * 65), throwsArgumentError);
    });

    test('accepts the longest entity name', () {
      expect(_upsert(entity: 'a' * 64).entity, 'a' * 64);
    });

    test('rejects an empty or too long entityId', () {
      expect(() => _upsert(entityId: ''), throwsArgumentError);
      expect(() => _upsert(entityId: 'a' * 129), throwsArgumentError);
    });

    test('accepts the longest entityId', () {
      expect(_upsert(entityId: 'a' * 128).entityId, 'a' * 128);
    });

    test('the main constructor rejects an upsert without payload', () {
      expect(
        () => Mutation(
          id: _id,
          entity: 'task',
          entityId: 't1',
          op: MutationOp.upsert,
          payload: null,
          hlc: _hlc(),
          status: MutationPending(0),
        ),
        throwsArgumentError,
      );
    });

    test('the main constructor rejects a delete with payload', () {
      expect(
        () => Mutation(
          id: _id,
          entity: 'task',
          entityId: 't1',
          op: MutationOp.delete,
          payload: {'a': 1},
          hlc: _hlc(),
          status: MutationPending(0),
        ),
        throwsArgumentError,
      );
    });
  });
}
