/// A Hybrid Logical Clock timestamp.
///
/// Combines a wall-clock reading with a logical counter, so timestamps stay
/// close to real time while still preserving causal order between devices.
final class Hlc implements Comparable<Hlc> {
  /// Creates a timestamp from its three parts.
  Hlc({required this.physicalMs, required this.counter, required this.nodeId}) {
    RangeError.checkValueInInterval(physicalMs, 0, maxPhysicalMs, 'physicalMs');
    RangeError.checkValueInInterval(counter, 0, maxCounter, 'counter');

    if (!_nodeIdPattern.hasMatch(nodeId)) {
      throw ArgumentError.value(
        nodeId,
        'nodeId',
        'Must be non-empty and contain only a-z, A-Z, 0-9 or _',
      );
    }
  }

  /// Throws a [FormatException] if [source] is not in the canonical format:
  /// 12 lowercase hex digits, a dash, 4 lowercase hex digits, a dash and the
  /// node id.
  factory Hlc.parse(String source) {
    final match = _encodedPattern.firstMatch(source);

    if (match == null) {
      throw FormatException('Invalid HLC format', source);
    }

    return Hlc(
      physicalMs: int.parse(match.group(1)!, radix: 16),
      counter: int.parse(match.group(2)!, radix: 16),
      nodeId: match.group(3)!,
    );
  }

  /// Largest [physicalMs] that fits in 48 bits (12 hexadecimal digits).
  static const int maxPhysicalMs = 0xFFFFFFFFFFFF;

  /// Largest [counter] that fits in 16 bits (4 hexadecimal digits).
  static const int maxCounter = 0xFFFF;

  static const int _physicalHexDigits = 12;
  static const int _counterHexDigits = 4;
  static const String _nodeIdSource = r'[A-Za-z0-9_]+';

  static final RegExp _nodeIdPattern = RegExp('^$_nodeIdSource\$');

  static final RegExp _encodedPattern = RegExp(
    '^([0-9a-f]{$_physicalHexDigits})'
    '-([0-9a-f]{$_counterHexDigits})'
    '-($_nodeIdSource)\$',
  );

  /// Wall-clock part, in milliseconds since the Unix epoch.
  final int physicalMs;

  /// Tells apart events that share the same [physicalMs].
  final int counter;

  /// Identifies the device that produced this timestamp.
  final String nodeId;

  @override
  int compareTo(Hlc other) {
    final byPhysical = physicalMs.compareTo(other.physicalMs);
    if (byPhysical != 0) return byPhysical;

    final byCounter = counter.compareTo(other.counter);
    if (byCounter != 0) return byCounter;

    return nodeId.compareTo(other.nodeId);
  }

  /// Encodes this timestamp as sortable text.
  ///
  /// The format is `<12 hex digits>-<4 hex digits>-<nodeId>`. Because the
  /// numeric parts have fixed width and lowercase hex, comparing two encoded
  /// strings gives the same order as [compareTo].
  String encode() {
    final physical = physicalMs
        .toRadixString(16)
        .padLeft(_physicalHexDigits, '0');
    final count = counter.toRadixString(16).padLeft(_counterHexDigits, '0');

    return '$physical-$count-$nodeId';
  }

  @override
  String toString() => encode();

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is Hlc &&
        physicalMs == other.physicalMs &&
        counter == other.counter &&
        nodeId == other.nodeId;
  }

  @override
  int get hashCode => Object.hash(physicalMs, counter, nodeId);
}
