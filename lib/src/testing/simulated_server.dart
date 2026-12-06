import 'dart:math';

import '../hlc/hlc.dart';
import '../mutation/mutation.dart';
import '../store/conflict_resolver.dart';
import '../store/last_writer_wins.dart';
import '../sync/pull_result.dart';
import '../sync/push_result.dart';
import '../sync/remote_change.dart';

/// A server that lives in memory, to test sync without a real one.
///
/// It is the reference for what a Tideline server must do:
///
/// - accept each mutation once, by its id, and answer a replay as accepted;
/// - decide which write wins by the [Hlc], with a [ConflictResolver];
/// - keep a feed of the changes, read through a cursor.
///
/// Its methods are synchronous because everything is in memory. The simulated
/// transport wraps them in the asynchronous [RemoteTransport] contract.
final class SimulatedServer {
  /// Creates an empty server.
  ///
  /// [_resolver] decides which of two writes to the same record wins. It keeps
  /// the last writer by default.
  SimulatedServer({ConflictResolver resolver = const LastWriterWins()})
    : _resolver = resolver;

  final ConflictResolver _resolver;

  /// The ids of every mutation received, to answer a replay without applying it.
  final Set<String> _seen = {};

  /// The last accepted write of each record, by entity name and record id.
  ///
  /// A null payload is a tombstone.
  final Map<(String, String), ({Map<String, Object?>? payload, Hlc hlc})>
  _records = {};

  /// Every change that won, in the order the server accepted it.
  final List<RemoteChange> _feed = [];

  /// How many changes the feed holds.
  int get changeCount => _feed.length;

  /// The current record of [entityId] in [entity], or null if there is none.
  ///
  /// A deleted record also reads as null.
  Map<String, Object?>? recordOf(String entity, String entityId) =>
      _records[(entity, entityId)]?.payload;

  /// The stamp of the last write accepted for [entityId] in [entity], or null
  /// if it was never written.
  Hlc? hlcOf(String entity, String entityId) =>
      _records[(entity, entityId)]?.hlc;

  /// Receives [batch] and answers one result per mutation, in the same order.
  ///
  /// Every mutation is accepted. One whose id was seen before is not applied
  /// again. One that loses to a newer write is accepted too, but it does not
  /// reach the feed.
  List<PushResult> push(List<Mutation> batch) => [
    for (final mutation in batch) _receive(mutation),
  ];

  /// Returns up to [limit] changes after [cursor], and the cursor to continue
  /// from. A null [cursor] means from the beginning.
  ///
  /// Throws an [ArgumentError] if [limit] is not positive or [cursor] points
  /// outside the feed, and a [FormatException] if [cursor] is not a number.
  PullResult pull({String? cursor, required int limit}) {
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive');
    }

    final start = cursor == null ? 0 : int.parse(cursor);
    if (start < 0 || start > _feed.length) {
      throw ArgumentError.value(cursor, 'cursor', 'Points outside the feed');
    }

    final end = min(start + limit, _feed.length);
    return PullResult(
      changes: _feed.sublist(start, end),
      nextCursor: '$end',
      hasMore: end < _feed.length,
    );
  }

  PushResult _receive(Mutation mutation) {
    if (_seen.add(mutation.id)) _apply(mutation);
    return PushAccepted(mutation.id);
  }

  void _apply(Mutation mutation) {
    final key = (mutation.entity, mutation.entityId);

    if (!_resolver.incomingWins(
      current: _records[key]?.hlc,
      incoming: mutation.hlc,
    )) {
      return;
    }

    _records[key] = (payload: mutation.payload, hlc: mutation.hlc);
    _feed.add(
      RemoteChange(
        entity: mutation.entity,
        entityId: mutation.entityId,
        op: mutation.op,
        payload: mutation.payload,
        hlc: mutation.hlc,
      ),
    );
  }
}
