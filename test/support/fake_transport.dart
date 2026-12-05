import 'package:tideline/tideline.dart';

/// A transport for tests. It records every batch and answers as told.
class FakeTransport implements RemoteTransport {
  /// Every batch received, in order.
  final List<List<Mutation>> pushed = [];

  /// Decides the answer to a batch. By default it accepts everything.
  Future<List<PushResult>> Function(List<Mutation> batch) onPush = (
    batch,
  ) async => [for (final m in batch) PushAccepted(m.id)];

  @override
  Future<List<PushResult>> push(List<Mutation> batch) {
    pushed.add(List.of(batch));
    return onPush(batch);
  }
}
