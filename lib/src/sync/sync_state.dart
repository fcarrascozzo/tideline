import '../hlc/hlc.dart';

/// What a device keeps between runs to resume syncing where ir stopped.
///
/// Immutable. Use [copyWith] to move to the next state.
final class SyncState {
  /// Creates a state for the device [nodeId].
  ///
  /// throws an [ArgumentError] if [NodeId] is not a valid [Hlc] node id.
  SyncState({required this.nodeId, this.cursor, this.lastHlc}) {
    if (!Hlc.isValidNodeId(nodeId)) {
      throw ArgumentError.value(
        nodeId,
        'nodeId',
        'Must have 1 to ${Hlc.maxNodeIdLength} characters from a-z, A-Z, 0-9 '
            'or _',
      );
    }
  }

  /// The state of a device that never synced: no cursor, no timestamp.
  SyncState.initial({required String nodeId}) : this(nodeId: nodeId);

  /// The stable identity of this device.
  final String nodeId;

  /// Where the last pull stopped. Opaque to the client, null before the first
  /// pull.
  final String? cursor;

  /// The last timestamp this device issued, or null if it never issued one.
  ///
  /// It feeds `lastSeen` int the `HlcClock` on restart, so the clock never goes
  /// back in time.
  final Hlc? lastHlc;

  /// Returns a copy with the given fields replaced.
  ///
  /// A null argument keeps the current value, so this cannot clear [cursor]
  /// or [lastHlc]. That is fine here: once set, neither goes back to null.
  SyncState copyWith({String? cursor, Hlc? lastHlc}) => SyncState(
    nodeId: nodeId,
    cursor: cursor ?? this.cursor,
    lastHlc: lastHlc ?? this.lastHlc,
  );

  @override
  bool operator ==(Object other) =>
      other is SyncState &&
      other.nodeId == nodeId &&
      other.cursor == cursor &&
      other.lastHlc == lastHlc;

  @override
  int get hashCode => Object.hash(nodeId, cursor, lastHlc);
}
