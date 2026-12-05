import 'package:tideline/tideline.dart';

/// A transport for tests. It records every call and answers as told.
class FakeTransport implements RemoteTransport {
  /// Every batch received by [push], in order.
  final List<List<Mutation>> pushed = [];

  /// Every call to [pull], in order.
  final List<({String? cursor, int limit})> pulled = [];

  /// Decides the answer to a batch. By default it accepts everything.
  Future<List<PushResult>> Function(List<Mutation> batch) onPush = (
    batch,
  ) async => [for (final m in batch) PushAccepted(m.id)];

  /// Decides the answer to a pull. By default there is nothing new, and the
  /// cursor stays where it was.
  Future<PullResult> Function(String? cursor, int limit) onPull = (
    cursor,
    limit,
  ) async => PullResult(changes: const [], nextCursor: cursor ?? 'start');

  @override
  Future<List<PushResult>> push(List<Mutation> batch) {
    pushed.add(List.of(batch));
    return onPush(batch);
  }

  @override
  Future<PullResult> pull({String? cursor, required int limit}) {
    pulled.add((cursor: cursor, limit: limit));
    return onPull(cursor, limit);
  }
}
