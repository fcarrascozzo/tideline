import '../hlc/hlc_clock.dart';
import '../id/uuid_v7_id_generator.dart';
import '../mutation/mutation.dart';
import '../store/in_memory_local_store.dart';
import '../sync/sync_engine.dart';
import '../sync/sync_report.dart';
import '../sync/transport_exception.dart';
import 'simulated_network.dart';
import 'simulated_transport.dart';

/// A device for simulation tests: a store, a clock, an id generator and a
/// [SyncEngine] wired to a [SimulatedNetwork].
///
/// The clock of the device is the virtual time of the network, and the random
/// part of its ids comes from the seed, so a run repeats.
final class SimulatedDevice {
  /// Creates a device named [nodeId] on [network].
  ///
  /// [batchSize], [maxAttempts] and [pageSize] go to its [SyncEngine].
  SimulatedDevice({
    required this.nodeId,
    required this.network,
    int batchSize = 50,
    int maxAttempts = 5,
    int pageSize = 100,
  }) : _batchSize = batchSize,
       _maxAttempts = maxAttempts,
       _pageSize = pageSize,
       store = InMemoryLocalStore(nodeId: nodeId),
       clock = HlcClock(nodeId: nodeId, clock: network),
       _ids = UuidV7IdGenerator(clock: network, random: network.newRandom());

  /// The name of this device in the simulation.
  final String nodeId;

  /// The network this device talks through.
  final SimulatedNetwork network;

  /// Where the device keeps its queue and its records.
  final InMemoryLocalStore store;

  /// The hybrid logical clock of the device.
  final HlcClock clock;

  final UuidV7IdGenerator _ids;
  final int _batchSize;
  final int _maxAttempts;
  final int _pageSize;

  final Set<(String, String)> _touched = {};

  /// The engine that syncs this device, through a [SimulatedTransport].
  late final SyncEngine engine = SyncEngine(
    outbox: store,
    records: store,
    clock: clock,
    transport: SimulatedTransport(network),
    batchSize: _batchSize,
    maxAttempts: _maxAttempts,
    pageSize: _pageSize,
  );

  /// The records this device changed locally, as entity and record id.
  Set<(String, String)> get touched => Set.unmodifiable(_touched);

  /// Saves [payload] as the record [entityId] of [entity] and queues the
  /// mutation.
  Future<void> upsert(
    String entity,
    String entityId,
    Map<String, Object?> payload,
  ) async {
    await store.applyLocal(
      Mutation.upsert(
        id: _ids.next(),
        entity: entity,
        entityId: entityId,
        payload: payload,
        hlc: clock.send(),
      ),
    );
    _touched.add((entity, entityId));
  }

  /// Deletes the record [entityId] of [entity] and queues the mutation.
  Future<void> delete(String entity, String entityId) async {
    await store.applyLocal(
      Mutation.delete(
        id: _ids.next(),
        entity: entity,
        entityId: entityId,
        hlc: clock.send(),
      ),
    );
    _touched.add((entity, entityId));
  }

  /// Runs one full sync pass.
  ///
  /// Returns null if the pull failed with a [TransportException]. The push
  /// already handles its own failures inside the engine.
  Future<SyncReport?> sync() async {
    try {
      return await engine.syncOnce();
    } on TransportException {
      return null;
    }
  }
}
