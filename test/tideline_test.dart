import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

void main() {
  test('exposes the HLC API through the public library', () {
    final hlcClock = HlcClock(nodeId: 'a', clock: const SystemClock());

    final first = hlcClock.send();

    expect(hlcClock.send().compareTo(first), isPositive);
  });

  test('exposes the mutation, sync state and codec API', () {
    final hlc = HlcClock(nodeId: 'a', clock: const SystemClock()).send();
    final mutation = Mutation.delete(
      id: '018f3b7e-1c2d-7a4b-8c9d-0123456789ab',
      entity: 'task',
      entityId: 't1',
      hlc: hlc,
    );
    final state = SyncState.initial(nodeId: 'a');

    expect(mutation.op, MutationOp.delete);
    expect(mutation.markInFlight().status, isA<MutationInFlight>());
    expect(state.cursor, isNull);
    expect(Hlc.isValidNodeId('a'), isTrue);
  });

  test('exposes the EntityCodec contract', () {
    final codec = _NoteCodec();

    expect(codec.entity, 'note');
  });
}

final class _NoteCodec implements EntityCodec<String> {
  @override
  String get entity => 'note';

  @override
  String idOf(String value) => value;

  @override
  Map<String, Object?> encode(String value) => {'text': value};

  @override
  String decode(Map<String, Object?> map) => map['text']! as String;
}
