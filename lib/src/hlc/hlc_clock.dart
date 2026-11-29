import '../clock.dart';
import 'hlc.dart';
import 'hlc_exception.dart';

/// Generates [Hlc] timestamps for a single device.
///
/// Keeps the last timestamp it produced, so every new timestamp is greater
/// than all previous ones, even if the wall clock stops or goes backwards.
final class HlcClock {
  /// Creates a generator for the device identified by [nodeId].
  HlcClock({required this.nodeId, required this._clock}) : _last = Hlc(physicalMs: 0, counter: 0, nodeId: nodeId);

  /// Identifies the device that owns this clock.
  final String nodeId;

  final Clock _clock;

  Hlc _last;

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

    _last = Hlc(physicalMs: _last.physicalMs, counter: _last.counter + 1, nodeId: nodeId);
    return _last;
  }
}
