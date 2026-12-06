import 'dart:convert';

import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/mutation/mutation.dart';
import 'package:tideline/src/mutation/mutation_stage.dart';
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

Map<String, Object?> _validJson() => {
  'id': _id,
  'entity': 'task',
  'entityId': 't1',
  'op': 'upsert',
  'payload': {'title': 'x'},
  'hlc': _hlc().encode(),
};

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

    test('rejects an id written in uppercase', () {
      expect(() => _upsert(id: _id.toUpperCase()), throwsArgumentError);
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

    test('rejects an entityId with control characters or only spaces', () {
      expect(() => _upsert(entityId: '   '), throwsArgumentError);
      expect(() => _upsert(entityId: 'a\nb'), throwsArgumentError);
      expect(() => _upsert(entityId: 'a\u0000b'), throwsArgumentError);
      expect(() => _upsert(entityId: 'a\tb'), throwsArgumentError);
    });

    test('accepts spaces inside an entityId', () {
      expect(_upsert(entityId: 'my task').entityId, 'my task');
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

  group('stage', () {
    test('a pending mutation is in the pending stage', () {
      expect(_build(status: MutationPending(0)).stage, MutationStage.pending);
    });

    test('an in flight mutation is in the inFlight stage', () {
      expect(_build(status: MutationInFlight(1)).stage, MutationStage.inFlight);
    });

    test('an acked mutation is in the acked stage', () {
      expect(_build(status: const MutationAcked()).stage, MutationStage.acked);
    });

    test('a rejected mutation is in the rejected stage', () {
      expect(
        _build(status: MutationRejected('invalid')).stage,
        MutationStage.rejected,
      );
    });

    test('a failed mutation is in the failed stage', () {
      expect(
        _build(status: MutationFailed(2, 'timeout')).stage,
        MutationStage.failed,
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
      final mutation = _build(
        status: MutationInFlight(1),
      ).markRejected('invalid payload');

      expect(mutation.status, MutationRejected('invalid payload'));
    });

    test('markFailed moves in flight to failed and counts the attempt', () {
      final mutation = _build(
        status: MutationInFlight(3),
      ).markFailed('timeout');

      expect(mutation.status, MutationFailed(4, 'timeout'));
    });

    test('retry moves in flight back to pending with one more attempt', () {
      final mutation = _build(status: MutationInFlight(1)).retry();

      expect(mutation.status, MutationPending(2));
    });

    test('requeue moves failed back to pending with zero attempts', () {
      final mutation = _build(status: MutationFailed(4, 'timeout')).requeue();

      expect(mutation.status, MutationPending(0));
    });

    test('requeue can keep the attempts of the failed mutation', () {
      final mutation = _build(
        status: MutationFailed(4, 'timeout'),
      ).requeue(keepAttempts: true);

      expect(mutation.status, MutationPending(4));
    });

    test('requeue keeping the attempts still needs a failed mutation', () {
      expect(
        () => _build(status: MutationPending(1)).requeue(keepAttempts: true),
        throwsStateError,
      );
      expect(
        () => _build(status: MutationInFlight(1)).requeue(keepAttempts: true),
        throwsStateError,
      );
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

  group('json', () {
    test('toJson has the transport shape for an upsert', () {
      expect(_upsert().toJson(), _validJson());
    });

    test('toJson leaves the payload out for a delete', () {
      final json = Mutation.delete(
        id: _id,
        entity: 'task',
        entityId: 't1',
        hlc: _hlc(),
      ).toJson();

      expect(json, {
        'id': _id,
        'entity': 'task',
        'entityId': 't1',
        'op': 'delete',
        'hlc': _hlc().encode(),
      });
    });

    test('an upsert survives a round trip', () {
      final mutation = _upsert();

      expect(Mutation.fromJson(mutation.toJson()), mutation);
    });

    test('a delete survives a round trip', () {
      final mutation = _build(op: MutationOp.delete);

      expect(Mutation.fromJson(mutation.toJson()), mutation);
    });

    test('survives a round trip through JSON text', () {
      final mutation = _upsert(
        payload: {
          'tags': ['a', 'b'],
          'meta': {'k': 1},
        },
      );

      final text = jsonEncode(mutation.toJson());
      final decoded = jsonDecode(text) as Map<String, Object?>;

      expect(Mutation.fromJson(decoded), mutation);
    });

    test('fromJson always starts pending, whatever the source status', () {
      final acked = _build(status: const MutationAcked());

      expect(Mutation.fromJson(acked.toJson()).status, MutationPending(0));
    });

    test('rejects a missing field', () {
      for (final key in ['id', 'entity', 'entityId', 'op', 'hlc']) {
        final json = _validJson()..remove(key);

        expect(
          () => Mutation.fromJson(json),
          throwsFormatException,
          reason: 'missing $key',
        );
      }
    });

    test('rejects a field with the wrong type', () {
      final wrong = <String, Object?>{
        'id': 1,
        'entity': 1,
        'entityId': 1,
        'op': 1,
        'hlc': 1,
        'payload': 'not a map',
      };

      for (final entry in wrong.entries) {
        final json = _validJson()..[entry.key] = entry.value;

        expect(
          () => Mutation.fromJson(json),
          throwsFormatException,
          reason: 'wrong type for ${entry.key}',
        );
      }
    });

    test('rejects an unknown op', () {
      final json = _validJson()..['op'] = 'merge';

      expect(() => Mutation.fromJson(json), throwsFormatException);
    });

    test('rejects an invalid hlc text', () {
      final json = _validJson()..['hlc'] = 'not-an-hlc';

      expect(() => Mutation.fromJson(json), throwsFormatException);
    });

    test('rejects invalid values as a FormatException', () {
      expect(
        () => Mutation.fromJson(_validJson()..['id'] = 'abc'),
        throwsFormatException,
      );
      expect(
        () => Mutation.fromJson(_validJson()..['entity'] = 'Bad Name'),
        throwsFormatException,
      );
      expect(
        () => Mutation.fromJson(_validJson()..['entityId'] = ''),
        throwsFormatException,
      );
    });

    test('rejects an id written in uppercase', () {
      expect(
        () => Mutation.fromJson(_validJson()..['id'] = _id.toUpperCase()),
        throwsFormatException,
      );
    });

    test('rejects an upsert without payload', () {
      final json = _validJson()..remove('payload');

      expect(() => Mutation.fromJson(json), throwsFormatException);
    });

    test('rejects a delete with a payload', () {
      final json = _validJson()..['op'] = 'delete';

      expect(() => Mutation.fromJson(json), throwsFormatException);
    });
  });

  group('payload', () {
    test('rejects values that JSON cannot carry', () {
      expect(
        () => _upsert(payload: {'when': DateTime.utc(2026)}),
        throwsArgumentError,
      );
    });

    test('keeps nested values apart from the caller', () {
      final tags = <Object?>['a'];
      final mutation = _upsert(payload: {'tags': tags});

      tags.add('b');

      expect(mutation.payload, {
        'tags': ['a'],
      });
    });

    test('makes nested values unmodifiable', () {
      final mutation = _upsert(
        payload: {
          'tags': ['a'],
          'meta': {'k': 1},
        },
      );

      expect(
        () => (mutation.payload!['tags']! as List<Object?>).add('b'),
        throwsUnsupportedError,
      );
      expect(
        () => (mutation.payload!['meta']! as Map<String, Object?>)['x'] = 1,
        throwsUnsupportedError,
      );
    });

    test('fromJson rejects such values as a FormatException', () {
      final json = _validJson()..['payload'] = {'when': DateTime.utc(2026)};

      expect(() => Mutation.fromJson(json), throwsFormatException);
    });
  });
}
