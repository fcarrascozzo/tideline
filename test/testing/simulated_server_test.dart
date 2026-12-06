import 'package:test/test.dart';
import 'package:tideline/testing.dart';
import 'package:tideline/tideline.dart';

import '../support/mutation_fixtures.dart';

/// A resolver that accepts every write, whatever its stamp.
final class _AlwaysIncoming implements ConflictResolver {
  @override
  bool incomingWins({required Hlc? current, required Hlc incoming}) => true;
}

void main() {
  late SimulatedServer server;

  setUp(() {
    server = SimulatedServer();
  });

  group('push', () {
    test('starts empty', () {
      expect(server.recordOf('task', 't1'), isNull);
      expect(server.hlcOf('task', 't1'), isNull);
      expect(server.changeCount, 0);
    });

    test('accepts every mutation, one result each, in order', () {
      final results = server.push([
        upsertMutation(1, entityId: 'a'),
        upsertMutation(2, entityId: 'b'),
      ]);

      expect(results, [
        PushAccepted(mutationId(1)),
        PushAccepted(mutationId(2)),
      ]);
    });

    test('an upsert makes the record current and keeps its stamp', () {
      final mutation = upsertMutation(1, payload: {'title': 'Buy milk'});

      server.push([mutation]);

      expect(server.recordOf('task', 't1'), {'title': 'Buy milk'});
      expect(server.hlcOf('task', 't1'), mutation.hlc);
    });

    test('keeps the same entityId apart in different entities', () {
      server.push([
        upsertMutation(1, entity: 'task', payload: {'a': 1}),
        upsertMutation(2, entity: 'note', payload: {'b': 2}),
      ]);

      expect(server.recordOf('task', 't1'), {'a': 1});
      expect(server.recordOf('note', 't1'), {'b': 2});
    });

    test('a newer upsert replaces the record', () {
      server.push([
        upsertMutation(1, payload: {'title': 'old'}),
      ]);
      server.push([
        upsertMutation(2, payload: {'title': 'new'}),
      ]);

      expect(server.recordOf('task', 't1'), {'title': 'new'});
      expect(server.changeCount, 2);
    });

    test('a replay of the same id is accepted and applied once', () {
      final mutation = upsertMutation(1);

      server.push([mutation]);
      final results = server.push([mutation]);

      expect(results, [PushAccepted(mutationId(1))]);
      expect(server.changeCount, 1);
    });

    test('a replay does not undo a newer write', () {
      server.push([
        upsertMutation(1, payload: {'title': 'old'}),
      ]);
      server.push([
        upsertMutation(2, payload: {'title': 'new'}),
      ]);

      server.push([
        upsertMutation(1, payload: {'title': 'old'}),
      ]);

      expect(server.recordOf('task', 't1'), {'title': 'new'});
      expect(server.changeCount, 2);
    });

    test('an older mutation is accepted but never reaches the feed', () {
      server.push([
        upsertMutation(2, payload: {'title': 'new'}),
      ]);

      final results = server.push([
        upsertMutation(1, payload: {'title': 'old'}),
      ]);

      expect(results, [PushAccepted(mutationId(1))]);
      expect(server.recordOf('task', 't1'), {'title': 'new'});
      expect(server.changeCount, 1);
    });

    test('a delete leaves a tombstone that keeps its stamp', () {
      final delete = deleteMutation(2);
      server.push([upsertMutation(1)]);

      server.push([delete]);

      expect(server.recordOf('task', 't1'), isNull);
      expect(server.hlcOf('task', 't1'), delete.hlc);
    });

    test('an older upsert loses against a tombstone', () {
      server.push([deleteMutation(2)]);

      server.push([upsertMutation(1)]);

      expect(server.recordOf('task', 't1'), isNull);
      expect(server.changeCount, 1);
    });

    test('a newer upsert brings a deleted record back', () {
      server.push([deleteMutation(1)]);

      server.push([
        upsertMutation(2, payload: {'title': 'back'}),
      ]);

      expect(server.recordOf('task', 't1'), {'title': 'back'});
    });

    test('uses the resolver it was given', () {
      server = SimulatedServer(resolver: _AlwaysIncoming());
      server.push([
        upsertMutation(2, payload: {'title': 'new'}),
      ]);

      server.push([
        upsertMutation(1, payload: {'title': 'old'}),
      ]);

      expect(server.recordOf('task', 't1'), {'title': 'old'});
    });
  });

  group('pull', () {
    test('is empty at the start of an empty feed', () {
      final page = server.pull(limit: 10);

      expect(page.changes, isEmpty);
      expect(page.nextCursor, '0');
      expect(page.hasMore, isFalse);
    });

    test('returns the changes in the order they were accepted', () {
      server.push([
        upsertMutation(1, entityId: 'a'),
        upsertMutation(2, entityId: 'b'),
      ]);

      final page = server.pull(limit: 10);

      expect(page.changes.map((c) => c.entityId), ['a', 'b']);
      expect(page.nextCursor, '2');
      expect(page.hasMore, isFalse);
    });

    test('carries the content of each change', () {
      final mutation = upsertMutation(1, payload: {'title': 'Buy milk'});
      server.push([mutation]);

      final change = server.pull(limit: 10).changes.single;

      expect(change.entity, 'task');
      expect(change.entityId, 't1');
      expect(change.op, MutationOp.upsert);
      expect(change.payload, {'title': 'Buy milk'});
      expect(change.hlc, mutation.hlc);
    });

    test('a delete reaches the feed with no payload', () {
      server.push([deleteMutation(1)]);

      final change = server.pull(limit: 10).changes.single;

      expect(change.op, MutationOp.delete);
      expect(change.payload, isNull);
    });

    test('pages through the feed by the limit and the cursor', () {
      server.push([
        upsertMutation(1, entityId: 'a'),
        upsertMutation(2, entityId: 'b'),
        upsertMutation(3, entityId: 'c'),
      ]);

      final first = server.pull(limit: 2);
      final second = server.pull(cursor: first.nextCursor, limit: 2);

      expect(first.changes.map((c) => c.entityId), ['a', 'b']);
      expect(first.nextCursor, '2');
      expect(first.hasMore, isTrue);
      expect(second.changes.map((c) => c.entityId), ['c']);
      expect(second.nextCursor, '3');
      expect(second.hasMore, isFalse);
    });

    test('at the end of the feed it is empty and the cursor stays', () {
      server.push([upsertMutation(1)]);

      final page = server.pull(cursor: '1', limit: 10);

      expect(page.changes, isEmpty);
      expect(page.nextCursor, '1');
      expect(page.hasMore, isFalse);
    });

    test('rejects a limit that is not positive', () {
      expect(() => server.pull(limit: 0), throwsArgumentError);
    });

    test('rejects a cursor outside the feed', () {
      server.push([upsertMutation(1)]);

      expect(() => server.pull(cursor: '5', limit: 10), throwsArgumentError);
      expect(() => server.pull(cursor: '-1', limit: 10), throwsArgumentError);
    });

    test('rejects a cursor that is not a number', () {
      expect(
        () => server.pull(cursor: 'abc', limit: 10),
        throwsFormatException,
      );
    });
  });
}
