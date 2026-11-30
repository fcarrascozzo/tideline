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

Mutation _build({
  String id = _id,
  String entity = 'task',
  String entityId = 't1',
  MutationOp op = MutationOp.upsert,
  Map<String, Object?>? payload,
  Hlc? hlc,
  MutationStatus? status,
}) => Mutation(
  id: id,
  entity: entity,
  entityId: entityId,
  op: op,
  payload: op == MutationOp.delete ? null : (payload ?? {'title': 'x'}),
  hlc: hlc ?? _hlc(),
  status: status ?? MutationPending(0),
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

  group('equality', () {
    Map<String, Object?> nested() => {
      'tags': ['a', 'b'],
      'meta': {'k': 1},
    };

    test('is equal when all fields are equal, even with nested payloads', () {
      expect(_build(payload: nested()), _build(payload: nested()));
    });

    test('has the same hashCode when equal', () {
      expect(
        _build(payload: nested()).hashCode,
        _build(payload: nested()).hashCode,
      );
    });

    test('two deletes with the same fields are equal', () {
      final a = _build(op: MutationOp.delete);
      final b = _build(op: MutationOp.delete);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('differs when any field differs', () {
      final base = _build(payload: nested());

      expect(
        base,
        isNot(_build(payload: nested(), id: '${_id.substring(0, 35)}c')),
      );
      expect(base, isNot(_build(payload: nested(), entity: 'note')));
      expect(base, isNot(_build(payload: nested(), entityId: 't2')));
      expect(base, isNot(_build(op: MutationOp.delete)));
      expect(base, isNot(_build(payload: {'title': 'other'})));
      expect(
        base,
        isNot(
          _build(
            payload: {
              'tags': ['a'],
              'meta': {'k': 1},
            },
          ),
        ),
      );
      expect(
        base,
        isNot(
          _build(
            payload: nested(),
            hlc: Hlc(physicalMs: 2000, counter: 0, nodeId: 'a'),
          ),
        ),
      );
      expect(
        base,
        isNot(_build(payload: nested(), status: MutationInFlight(0))),
      );
    });
  });

  group('transitions', () {
    test('markInFlight moves pending to in flight and keeps the rest', () {
      final pending = _build(status: MutationPending(2));

      final inFlight = pending.markInFlight();

      expect(inFlight.status, MutationInFlight(2));
      expect(inFlight.id, pending.id);
      expect(inFlight.payload, pending.payload);
      expect(inFlight.hlc, pending.hlc);
      expect(pending.status, MutationPending(2));
    });

    test('markAcked moves in flight to acked', () {
      final mutation = _build(status: MutationInFlight(1)).markAcked();

      expect(mutation.status, const MutationAcked());
    });

    test('markRejected moves in flight to rejected with the reason', () {
      final mutation = _build(status: MutationInFlight(1))
          .markRejected('invalid payload');

      expect(mutation.status, MutationRejected('invalid payload'));
    });

    test('markFailed moves in flight to failed and keeps attempts', () {
      final mutation = _build(status: MutationInFlight(3))
          .markFailed('timeout');

      expect(mutation.status, MutationFailed(3, 'timeout'));
    });

    test('retry moves in flight back to pending with one more attempt', () {
      final mutation = _build(status: MutationInFlight(1)).retry();

      expect(mutation.status, MutationPending(2));
    });

    test('requeue moves failed back to pending with zero attempts', () {
      final mutation = _build(status: MutationFailed(4, 'timeout')).requeue();

      expect(mutation.status, MutationPending(0));
    });

    test('a pending mutation can only start', () {
      final pending = _build(status: MutationPending(1));

      expect(pending.markAcked, throwsStateError);
      expect(() => pending.markRejected('x'), throwsStateError);
      expect(() => pending.markFailed('x'), throwsStateError);
      expect(pending.retry, throwsStateError);
      expect(pending.requeue, throwsStateError);
    });

    test('an in flight mutation cannot start again or be requeued', () {
      final inFlight = _build(status: MutationInFlight(1));

      expect(inFlight.markInFlight, throwsStateError);
      expect(inFlight.requeue, throwsStateError);
    });

    test('an acked mutation accepts no transition', () {
      final acked = _build(status: const MutationAcked());

      expect(acked.markInFlight, throwsStateError);
      expect(acked.markAcked, throwsStateError);
      expect(() => acked.markRejected('x'), throwsStateError);
      expect(() => acked.markFailed('x'), throwsStateError);
      expect(acked.retry, throwsStateError);
      expect(acked.requeue, throwsStateError);
    });

    test('a rejected mutation accepts no transition', () {
      final rejected = _build(status: MutationRejected('no'));

      expect(rejected.markInFlight, throwsStateError);
      expect(rejected.markAcked, throwsStateError);
      expect(() => rejected.markRejected('x'), throwsStateError);
      expect(() => rejected.markFailed('x'), throwsStateError);
      expect(rejected.retry, throwsStateError);
      expect(rejected.requeue, throwsStateError);
    });

    test('a failed mutation can only be requeued', () {
      final failed = _build(status: MutationFailed(1, 'timeout'));

      expect(failed.markInFlight, throwsStateError);
      expect(failed.markAcked, throwsStateError);
      expect(() => failed.markRejected('x'), throwsStateError);
      expect(() => failed.markFailed('x'), throwsStateError);
      expect(failed.retry, throwsStateError);
    });
  });
}
