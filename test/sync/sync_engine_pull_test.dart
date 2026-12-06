import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

import '../support/fake_clock.dart';
import '../support/fake_transport.dart';

void main() {
  late InMemoryLocalStore store;
  late FakeTransport transport;
  late HlcClock clock;
  late SyncEngine engine;

  setUp(() {
    store = InMemoryLocalStore(nodeId: 'device_1');
    transport = FakeTransport();
    clock = HlcClock(nodeId: 'device_1', clock: FakeClock(5000));
    engine = SyncEngine(
      outbox: store,
      records: store,
      clock: clock,
      transport: transport,
    );
  });

  Hlc stamp(int ms) => Hlc(physicalMs: ms, counter: 0, nodeId: 'server_1');

  RemoteChange upsert(String id, String title, {int ms = 1000}) => RemoteChange(
    entity: 'task',
    entityId: id,
    op: MutationOp.upsert,
    payload: {'title': title},
    hlc: stamp(ms),
  );

  RemoteChange delete(String id) => RemoteChange(
    entity: 'task',
    entityId: id,
    op: MutationOp.delete,
    payload: null,
    hlc: stamp(1000),
  );

  void serve(List<PullResult> pages) {
    var next = 0;
    transport.onPull = (cursor, limit) async => pages[next++];
  }

  Future<String?> savedCursor() async => (await store.loadState()).cursor;

  group('pullOnce', () {
    test('applies upserts and deletes to the record store', () async {
      await store.put('task', 't2', {'title': 'old'}, hlc: stamp(500));
      serve([
        PullResult(
          changes: [upsert('t1', 'new'), delete('t2')],
          nextCursor: 'c1',
        ),
      ]);

      final report = await engine.pullOnce();

      expect(await store.recordOf('task', 't1'), {'title': 'new'});
      expect(await store.recordOf('task', 't2'), isNull);
      expect(report, const PullReport(applied: 2, pages: 1));
    });

    test('starts with no cursor and asks for a page of the set size', () async {
      engine = SyncEngine(
        outbox: store,
        records: store,
        clock: clock,
        transport: transport,
        pageSize: 25,
      );

      await engine.pullOnce();

      expect(transport.pulled, [(cursor: null, limit: 25)]);
    });

    test('saves the cursor of the page', () async {
      serve([
        PullResult(changes: [upsert('t1', 'a')], nextCursor: 'c1'),
      ]);

      await engine.pullOnce();

      expect(await savedCursor(), 'c1');
    });

    test('starts the next pull from the saved cursor', () async {
      serve([
        PullResult(changes: const [], nextCursor: 'c1'),
        PullResult(changes: const [], nextCursor: 'c2'),
      ]);

      await engine.pullOnce();
      await engine.pullOnce();

      expect(transport.pulled.last.cursor, 'c1');
      expect(await savedCursor(), 'c2');
    });

    test('follows the pages until there is no more', () async {
      serve([
        PullResult(
          changes: [upsert('t1', 'a')],
          nextCursor: 'c1',
          hasMore: true,
        ),
        PullResult(changes: [upsert('t2', 'b')], nextCursor: 'c2'),
      ]);

      final report = await engine.pullOnce();

      expect(report, const PullReport(applied: 2, pages: 2));
      expect(transport.pulled.map((p) => p.cursor), [null, 'c1']);
      expect(await savedCursor(), 'c2');
    });

    test('an empty page still saves the cursor', () async {
      final report = await engine.pullOnce();

      expect(report, const PullReport(pages: 1));
      expect(await savedCursor(), 'start');
    });

    test('absorbs the server timestamps and saves the clock', () async {
      serve([
        PullResult(changes: [upsert('t1', 'a', ms: 5500)], nextCursor: 'c1'),
      ]);

      await engine.pullOnce();

      expect(clock.last.physicalMs, 5500);
      expect((await store.loadState()).lastHlc, clock.last);
    });

    test('a timestamp too far ahead applies nothing from the page', () async {
      serve([
        PullResult(
          changes: [
            upsert('t1', 'a'),
            upsert('t2', 'b', ms: 5000 + 120000),
          ],
          nextCursor: 'c1',
        ),
      ]);

      await expectLater(engine.pullOnce(), throwsA(isA<HlcDriftException>()));

      expect(await store.recordOf('task', 't1'), isNull);
      expect(await savedCursor(), isNull);
    });

    test('a transport failure goes up and keeps the cursor', () async {
      transport.onPull = (cursor, limit) async =>
          throw const TransportException('offline');

      await expectLater(engine.pullOnce(), throwsA(isA<TransportException>()));

      expect(await savedCursor(), isNull);
    });

    test('a failure on a later page keeps what the first page did', () async {
      var calls = 0;
      transport.onPull = (cursor, limit) async {
        calls++;
        if (calls == 1) {
          return PullResult(
            changes: [upsert('t1', 'a')],
            nextCursor: 'c1',
            hasMore: true,
          );
        }
        throw const TransportException('offline');
      };

      await expectLater(engine.pullOnce(), throwsA(isA<TransportException>()));

      expect(await store.recordOf('task', 't1'), {'title': 'a'});
      expect(await savedCursor(), 'c1');
    });

    test('stops a server that says there is more but stands still', () async {
      transport.onPull = (cursor, limit) async =>
          PullResult(changes: const [], nextCursor: 'c1', hasMore: true);

      await expectLater(engine.pullOnce(), throwsStateError);
    });

    test('an empty page that keeps the cursor is not an error', () async {
      await engine.pullOnce();

      final report = await engine.pullOnce();

      expect(report, const PullReport(pages: 1));
    });

    test('applying the same page again ends in the same records', () async {
      serve([
        PullResult(changes: [upsert('t1', 'a')], nextCursor: 'c1'),
        PullResult(changes: [upsert('t1', 'a')], nextCursor: 'c1'),
      ]);

      await engine.pullOnce();
      await engine.pullOnce();

      expect(await store.recordOf('task', 't1'), {'title': 'a'});
    });
  });

  test('rejects a page size that is not positive', () {
    expect(
      () => SyncEngine(
        outbox: store,
        records: store,
        clock: clock,
        transport: transport,
        pageSize: 0,
      ),
      throwsArgumentError,
    );
  });
}
