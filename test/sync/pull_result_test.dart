import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

RemoteChange _change() => RemoteChange(
  entity: 'task',
  entityId: 't1',
  op: MutationOp.delete,
  payload: null,
  hlc: Hlc(physicalMs: 2000, counter: 1, nodeId: 'server_1'),
);

void main() {
  test('keeps its fields and says there is no more by default', () {
    final result = PullResult(changes: [_change()], nextCursor: 'c1');

    expect(result.changes, [_change()]);
    expect(result.nextCursor, 'c1');
    expect(result.hasMore, isFalse);
    expect(
      PullResult(changes: const [], nextCursor: 'c1', hasMore: true).hasMore,
      isTrue,
    );
  });

  test('copies the changes into an unmodifiable list', () {
    final list = [_change()];
    final result = PullResult(changes: list, nextCursor: 'c1');

    list.clear();

    expect(result.changes, hasLength(1));
    expect(() => result.changes.add(_change()), throwsUnsupportedError);
  });

  test('rejects an empty cursor', () {
    expect(
      () => PullResult(changes: const [], nextCursor: ''),
      throwsArgumentError,
    );
  });
}
