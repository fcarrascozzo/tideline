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

  test('exposes the id generator and the local store API', () async {
    final ids = UuidV7IdGenerator(clock: const SystemClock());
    final LocalStore store = InMemoryLocalStore(nodeId: 'a');
    final hlc = HlcClock(nodeId: 'a', clock: const SystemClock()).send();

    await store.applyLocal(
      Mutation.upsert(
        id: ids.next(),
        entity: 'task',
        entityId: 't1',
        payload: {'title': 'Buy milk'},
        hlc: hlc,
      ),
    );

    expect(await store.recordOf('task', 't1'), {'title': 'Buy milk'});
    expect(await store.claimPending(limit: 10), hasLength(1));
  });

  test('exposes the Outbox and RecordStore ports', () async {
    final store = InMemoryLocalStore(nodeId: 'a');
    final Outbox outbox = store;
    final RecordStore records = store;

    await records.put('task', 't1', {
      'title': 'Buy milk',
    }, hlc: Hlc(physicalMs: 1000, counter: 0, nodeId: 'a'));

    expect(await records.recordOf('task', 't1'), {'title': 'Buy milk'});
    expect(await outbox.loadState(), SyncState.initial(nodeId: 'a'));
  });

  test('exports the transport types', () {
    final RemoteTransport? transport = null;
    const PushResult result = PushAccepted('id');

    expect(transport, isNull);
    expect(result.mutationId, 'id');
    expect(const TransportException('x'), isA<Exception>());
  });

  test('exports the backoff policy', () {
    expect(BackoffPolicy().delayFor(1), const Duration(seconds: 2));
  });

  test('exports the sync engine', () {
    final store = InMemoryLocalStore(nodeId: 'device_1');
    final engine = SyncEngine(
      outbox: store,
      records: store,
      clock: HlcClock(nodeId: 'device_1', clock: const SystemClock()),
      transport: _NoTransport(),
    );

    expect(engine.batchSize, 50);
    expect(const PushReport().failed, 0);
    expect(const PullReport().pages, 0);
    expect(
      const SyncReport(push: PushReport(), pull: PullReport()).retryAfter,
      Duration.zero,
    );
  });

  test('exports the pull types', () {
    final change = RemoteChange(
      entity: 'task',
      entityId: 't1',
      op: MutationOp.delete,
      payload: null,
      hlc: Hlc(physicalMs: 2000, counter: 1, nodeId: 'server_1'),
    );

    expect(
      PullResult(changes: [change], nextCursor: 'c1').changes.single,
      change,
    );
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

class _NoTransport implements RemoteTransport {
  @override
  Future<List<PushResult>> push(List<Mutation> batch) async => [];

  @override
  Future<PullResult> pull({String? cursor, required int limit}) async =>
      PullResult(changes: const [], nextCursor: 'start');
}
