import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/sync/sync_state.dart';

Hlc _hlc(int physicalMs) =>
    Hlc(physicalMs: physicalMs, counter: 0, nodeId: 'device_1');

void main() {
  group('SyncState.initial', () {
    test('has no cursor and no last timestamp', () {
      final state = SyncState.initial(nodeId: 'device_1');

      expect(state.nodeId, 'device_1');
      expect(state.cursor, isNull);
      expect(state.lastHlc, isNull);
    });
  });

  group('SyncState', () {
    test('keeps the values it was given', () {
      final state = SyncState(
        nodeId: 'device_1',
        cursor: 'c-42',
        lastHlc: _hlc(1000),
      );

      expect(state.cursor, 'c-42');
      expect(state.lastHlc, _hlc(1000));
    });

    test('rejects an invalid nodeId', () {
      expect(() => SyncState.initial(nodeId: ''), throwsArgumentError);
      expect(() => SyncState.initial(nodeId: 'my-node'), throwsArgumentError);
      expect(
        () => SyncState(nodeId: 'a' * (Hlc.maxNodeIdLength + 1)),
        throwsArgumentError,
      );
    });

    test('copyWith changes only what was asked', () {
      final state = SyncState(
        nodeId: 'device_1',
        cursor: 'c-1',
        lastHlc: _hlc(1000),
      );

      final next = state.copyWith(cursor: 'c-2');

      expect(next.cursor, 'c-2');
      expect(next.lastHlc, _hlc(1000));
      expect(next.nodeId, 'device_1');
      expect(state.cursor, 'c-1');
    });

    test('copyWith without arguments gives an equal state', () {
      final state = SyncState(
        nodeId: 'device_1',
        cursor: 'c-1',
        lastHlc: _hlc(1000),
      );

      expect(state.copyWith(), state);
    });

    test('is equal when all fields are equal', () {
      final a = SyncState(
        nodeId: 'device_1',
        cursor: 'c-1',
        lastHlc: _hlc(1000),
      );
      final b = SyncState(
        nodeId: 'device_1',
        cursor: 'c-1',
        lastHlc: _hlc(1000),
      );

      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('differs when any field differs', () {
      final base = SyncState(
        nodeId: 'device_1',
        cursor: 'c-1',
        lastHlc: _hlc(1000),
      );

      expect(base, isNot(base.copyWith(cursor: 'c-2')));
      expect(base, isNot(base.copyWith(lastHlc: _hlc(2000))));
      expect(
        base,
        isNot(
          SyncState(nodeId: 'device_2', cursor: 'c-1', lastHlc: _hlc(1000)),
        ),
      );
      expect(base, isNot(SyncState.initial(nodeId: 'device_1')));
    });
  });
}
