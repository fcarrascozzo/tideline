import 'dart:math' show max;

import '../clock.dart';
import 'hlc.dart';
import 'hlc_exception.dart';

/// Generates [Hlc] timestamps for a single device.
///
/// Keeps the last timestamp it produced, so every new timestamp is greater
/// than all previous ones, even if the wall clock stops or goes backwards.
final class HlcClock {
  /// Creates a generator for the device identified by [nodeId].
  ///
  /// Pass [lastSeen], the last timestamp persisted by a previous run, after a
  /// restart. The clock then never produces a timestamp that is smaller than
  /// one it already produced, even if the device's wall clock is behind. Only
  /// the time parts of [lastSeen] are used, so it may come from another node.
  HlcClock({
    required this.nodeId,
    required this._clock,
    this.maxDrift = const Duration(minutes: 1),
    Hlc? lastSeen,
  }) : _last = Hlc(
         physicalMs: lastSeen?.physicalMs ?? 0,
         counter: lastSeen?.counter ?? 0,
         nodeId: nodeId,
       );

  /// Identifies the device that owns this clock.
  final String nodeId;

  /// How far ahead of the local wall clock a received timestamp may be.
  final Duration maxDrift;

  final Clock _clock;

  Hlc _last;

  /// The latest timestamp this clock produced, or its starting point.
  ///
  /// The sync engine persists this value so the clock can resume after a
  /// restart.
  Hlc get last => _last;

  /// Generates a new timestamp for a local event.
  ///
  /// Throws an [HlcCounterOverflowException] if the wall clock has not advanced
  /// and the logical counter is already at [Hlc.maxCounter].
  Hlc send() {
    final now = _clock.nowMs();

    if (now > _last.physicalMs) {
      _last = Hlc(physicalMs: now, counter: 0, nodeId: nodeId);
      return _last;
    }

    if (_last.counter >= Hlc.maxCounter) {
      throw HlcCounterOverflowException(_last.physicalMs);
    }

    _last = Hlc(
      physicalMs: _last.physicalMs,
      counter: _last.counter + 1,
      nodeId: nodeId,
    );
    return _last;
  }

  /// Absorbs a timestamp received from another device.
  ///
  /// Returns a new local timestamp that is greater than both [remote] and
  /// every timestamp this clock has produced so far.
  ///
  /// Throws an [HlcDriftException] if [remote] is ahead of the wall clock by
  /// more than [maxDrift], and an [HlcCounterOverflowException] if the logical
  /// counter would exceed [Hlc.maxCounter]. The clock keeps its state when
  /// either is thrown.
  Hlc receive(Hlc remote) {
    final now = _clock.nowMs();

    if (remote.physicalMs - now > maxDrift.inMilliseconds) {
      throw HlcDriftException(
        remotePhysicalMs: remote.physicalMs,
        localPhysicalMs: now,
        maxDrift: maxDrift,
      );
    }

    final physicalMs = max(now, max(_last.physicalMs, remote.physicalMs));

    final sameAsLast = physicalMs == _last.physicalMs;
    final sameAsRemote = physicalMs == remote.physicalMs;

    final counter = switch ((sameAsLast, sameAsRemote)) {
      (true, true) => max(_last.counter, remote.counter) + 1,
      (true, false) => _last.counter + 1,
      (false, true) => remote.counter + 1,
      (false, false) => 0,
    };

    if (counter > Hlc.maxCounter) {
      throw HlcCounterOverflowException(physicalMs);
    }

    _last = Hlc(physicalMs: physicalMs, counter: counter, nodeId: nodeId);

    return _last;
  }
}
