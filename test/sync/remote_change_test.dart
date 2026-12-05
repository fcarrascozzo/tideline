import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

Hlc _stamp([int counter = 1]) =>
    Hlc(physicalMs: 2000, counter: counter, nodeId: 'server_1');

RemoteChange _upsert({Map<String, Object?>? payload, Hlc? hlc}) => RemoteChange(
  entity: 'task',
  entityId: 't1',
  op: MutationOp.upsert,
  payload: payload ?? {'title': 'a'},
  hlc: hlc ?? _stamp(),
);

RemoteChange _delete() => RemoteChange(
  entity: 'task',
  entityId: 't1',
  op: MutationOp.delete,
  payload: null,
  hlc: _stamp(),
);

void main() {
  test('keeps the fields it was built with', () {
    final change = _upsert();

    expect(change.entity, 'task');
    expect(change.entityId, 't1');
    expect(change.op, MutationOp.upsert);
    expect(change.payload, {'title': 'a'});
    expect(change.hlc, _stamp());
  });

  test('an upsert needs a payload', () {
    expect(
      () => RemoteChange(
        entity: 'task',
        entityId: 't1',
        op: MutationOp.upsert,
        payload: null,
        hlc: _stamp(),
      ),
      throwsArgumentError,
    );
  });

  test('a delete has no payload', () {
    expect(
      () => RemoteChange(
        entity: 'task',
        entityId: 't1',
        op: MutationOp.delete,
        payload: {'title': 'a'},
        hlc: _stamp(),
      ),
      throwsArgumentError,
    );
  });

  test('copies the payload in depth and makes it unmodifiable', () {
    final original = <String, Object?>{
      'tags': <Object?>['a'],
    };
    final change = _upsert(payload: original);

    original['extra'] = 1;
    (original['tags']! as List<Object?>).add('b');

    expect(change.payload, {
      'tags': ['a'],
    });
    expect(() => change.payload!['x'] = 1, throwsUnsupportedError);
  });

  test('rejects a payload that JSON cannot carry', () {
    expect(
      () => _upsert(payload: {'when': DateTime(2026)}),
      throwsArgumentError,
    );
  });

  test('is equal when every field is the same', () {
    expect(_upsert(), _upsert());
    expect(_upsert().hashCode, _upsert().hashCode);
    expect(_delete(), _delete());
  });

  test('differs when the payload, the timestamp or the op differs', () {
    expect(_upsert(), isNot(_upsert(payload: {'title': 'b'})));
    expect(_upsert(), isNot(_upsert(hlc: _stamp(2))));
    expect(_upsert(), isNot(_delete()));
  });
}
