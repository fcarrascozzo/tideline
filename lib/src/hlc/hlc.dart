/// A Hybrid Logical Clock timestamp.
///
/// combines a wall-clock reading with a logical counter, so timestamps stay
/// close to real time while still preserving causal order between devices.
final class Hlc implements Comparable<Hlc> {
  /// Creates a timestamp from its three parts.
  Hlc({required this.physicalMs, required this.counter, required this.nodeId}) {
    RangeError.checkValueInInterval(physicalMs, 0, maxPhysicalMs, 'physicalMs');
    RangeError.checkValueInInterval(counter, 0, maxCounter, 'counter');

    if (!_nodeIdPattern.hasMatch(nodeId)) {
      throw ArgumentError.value(nodeId, 'nodeId', 'Must be non-empty and contain only a-z, A-Z, 0-9 or _');
    }
  }

  /// Largest [physicalMs] that fits in 48 bits (12 hexadecimal digits).
  static const int maxPhysicalMs = 0xFFFFFFFFFFFF;

  /// Largest [counter] that fits in 16 bits (4 hexadecimal digits).
  static const int maxCounter = 0xFFFF;

  static final RegExp _nodeIdPattern = RegExp(r'^[A-Za-z0-9_]+$');

  /// Wall-clock part, in milliseconds since the Unix epoch
  final int physicalMs;

  /// Tells apart events that share the same [physicalMs]
  final int counter;

  /// Identifies the device that produced this timestamp
  final String nodeId;

  @override
  int compareTo(Hlc other) {
    final byPhysical = physicalMs.compareTo(other.physicalMs);
    if (byPhysical != 0) return byPhysical;

    final byCounter = counter.compareTo(other.counter);
    if (byCounter != 0) return byCounter;

    return nodeId.compareTo(other.nodeId);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is Hlc && physicalMs == other.physicalMs && counter == other.counter && nodeId == other.nodeId;
  }

  @override
  int get hashCode => Object.hash(physicalMs, counter, nodeId);
}
