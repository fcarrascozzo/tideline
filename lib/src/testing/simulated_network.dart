import 'dart:math';

import '../clock.dart';
import 'fault_plan.dart';
import 'simulated_server.dart';

/// The simulated network: a seed, virtual time and the faults.
///
/// Everything random comes from the [seed], so the same seed always gives the
/// same run. Time is virtual: it only moves when a call spends latency or the
/// test calls [advance]. Nothing waits for real.
///
/// It is also the [Clock] of every simulated device.
final class SimulatedNetwork implements Clock {
  /// Creates a network.
  ///
  /// Each call spends between [minLatencyMs] and [maxLatencyMs] of virtual
  /// time. The virtual clock starts at [startMs].
  ///
  /// Throws an [ArgumentError] if [minLatencyMs] is negative or [maxLatencyMs]
  /// is lower than [minLatencyMs].
  SimulatedNetwork({
    required this.seed,
    FaultPlan? plan,
    SimulatedServer? server,
    this.startMs = 1700000000000,
    this.minLatencyMs = 5,
    this.maxLatencyMs = 50,
  }) : plan = plan ?? FaultPlan.none,
       server = server ?? SimulatedServer(),
       _random = Random(seed) {
    if (minLatencyMs < 0) {
      throw ArgumentError.value(
        minLatencyMs,
        'minLatencyMs',
        'Must not be negative',
      );
    }
    if (maxLatencyMs < minLatencyMs) {
      throw ArgumentError.value(
        maxLatencyMs,
        'maxLatencyMs',
        'Must not be lower than minLatencyMs',
      );
    }
  }

  /// The seed that makes the run repeatable. Print it when a test fails.
  final int seed;

  /// The virtual time the clock starts at, in milliseconds since the epoch.
  final int startMs;

  /// The least virtual time a call spends.
  final int minLatencyMs;

  /// The most virtual time a call spends.
  final int maxLatencyMs;

  /// The faults the network applies now. A test may change it between steps.
  FaultPlan plan;

  /// The server every simulated device talks to.
  final SimulatedServer server;

  final Random _random;

  int _elapsedMs = 0;
  int _held = 0;
  final List<({int dueMs, int order, void Function() deliver})> _queue = [];

  @override
  int nowMs() => startMs + _elapsedMs;

  /// A new [Random] derived from the seed, for a part that needs its own
  /// sequence, such as the id generator of a device.
  Random newRandom() => Random(_random.nextInt(1 << 32));

  /// Draws the fault of the next call, by the current [plan].
  NetworkFault nextFault() => plan.faultFor(_random.nextDouble());

  /// Spends the latency of one call and delivers what became due.
  void spendLatency() {
    final span = maxLatencyMs - minLatencyMs + 1;
    advance(Duration(milliseconds: minLatencyMs + _random.nextInt(span)));
  }

  /// How long a held request waits, between 1 ms and [FaultPlan.maxDelay].
  Duration nextDelay() =>
      Duration(milliseconds: 1 + _random.nextInt(plan.maxDelay.inMilliseconds));

  /// Holds [deliver] and runs it when the virtual time reaches [after] from now.
  void hold(Duration after, void Function() deliver) {
    _queue.add((
      dueMs: nowMs() + after.inMilliseconds,
      order: _held++,
      deliver: deliver,
    ));
  }

  /// How many held deliveries are still waiting.
  int get heldCount => _queue.length;

  /// Moves the virtual time forward and delivers what became due.
  ///
  /// Throws an [ArgumentError] if [duration] is negative.
  void advance(Duration duration) {
    if (duration.isNegative) {
      throw ArgumentError.value(duration, 'duration', 'Must not be negative');
    }

    _elapsedMs += duration.inMilliseconds;
    _deliver((entry) => entry.dueMs <= nowMs());
  }

  /// Delivers every held request now, in the order of their due time.
  void deliverAll() => _deliver((_) => true);

  void _deliver(
    bool Function(({int dueMs, int order, void Function() deliver})) isDue,
  ) {
    final due = _queue.where(isDue).toList()
      ..sort((a, b) {
        final byTime = a.dueMs.compareTo(b.dueMs);
        return byTime != 0 ? byTime : a.order.compareTo(b.order);
      });

    _queue.removeWhere(isDue);
    for (final entry in due) {
      entry.deliver();
    }
  }
}
