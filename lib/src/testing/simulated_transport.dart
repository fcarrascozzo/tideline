import '../mutation/mutation.dart';
import '../sync/pull_result.dart';
import '../sync/push_result.dart';
import '../sync/remote_transport.dart';
import '../sync/transport_exception.dart';
import 'fault_plan.dart';
import 'simulated_network.dart';

/// A [RemoteTransport] that talks to the server of a [SimulatedNetwork] and
/// lets the network break the call.
///
/// Every call spends virtual latency, and then the network draws what happens
/// to it, by its [FaultPlan]. One transport belongs to one device.
final class SimulatedTransport implements RemoteTransport {
  /// Creates a transport on [network].
  SimulatedTransport(SimulatedNetwork network) : _network = network;

  final SimulatedNetwork _network;

  /// Sends [batch] to the server, unless the network interferes.
  ///
  /// - No fault: the server handles it and the answer comes back.
  /// - Request lost: the server never sees it.
  /// - Answer lost: the server handles it, and the call still fails.
  /// - Duplicated: the server receives it twice, and the first answer comes
  ///   back.
  /// - Delayed: the call fails now, and the server receives the request later.
  ///   The answer of that late delivery is thrown away.
  ///
  /// Every failure is a [TransportException].
  @override
  Future<List<PushResult>> push(List<Mutation> batch) async {
    _network.spendLatency();
    final server = _network.server;

    switch (_network.nextFault()) {
      case NetworkFault.none:
        return server.push(batch);
      case NetworkFault.dropRequest:
        throw const TransportException('The request was lost');
      case NetworkFault.dropResponse:
        server.push(batch);
        throw const TransportException('The answer was lost');
      case NetworkFault.duplicate:
        final answer = server.push(batch);
        server.push(batch);
        return answer;
      case NetworkFault.delay:
        final late = List.of(batch);
        _network.hold(_network.nextDelay(), () => server.push(late));
        throw const TransportException('The call timed out');
    }
  }

  /// Asks the server for changes after [cursor], unless the network interferes.
  ///
  /// A pull only reads, so a lost answer leaves nothing behind and a duplicate
  /// changes nothing. A lost request and a delay both fail the call. The other
  /// faults let it through.
  @override
  Future<PullResult> pull({String? cursor, required int limit}) async {
    _network.spendLatency();

    switch (_network.nextFault()) {
      case NetworkFault.dropRequest || NetworkFault.delay:
        throw const TransportException('The request was lost');
      case NetworkFault.dropResponse:
        throw const TransportException('The answer was lost');
      case NetworkFault.none || NetworkFault.duplicate:
        return _network.server.pull(cursor: cursor, limit: limit);
    }
  }
}
