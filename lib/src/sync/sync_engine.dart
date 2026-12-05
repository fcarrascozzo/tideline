import 'dart:math' show max;

import '../mutation/mutation.dart';
import '../mutation/mutation_status.dart';
import '../store/outbox.dart';
import 'backoff_policy.dart';
import 'push_report.dart';
import 'push_result.dart';
import 'remote_transport.dart';
import 'transport_exception.dart';

/// Runs the sync cycle between an [Outbox] and a [RemoteTransport].
///
/// It never schedules anything: the app calls it and waits as long as the
/// report says.
final class SyncEngine {
  /// Creates an engine.
  ///
  /// Throws an [ArgumentError] if [batchSize] or [maxAttempts] is not positive.
  SyncEngine({
    required this._outbox,
    required this._transport,
    BackoffPolicy? backoff,
    this.batchSize = 50,
    this.maxAttempts = 5,
  }) : _backoff = backoff ?? BackoffPolicy() {
    if (batchSize <= 0) {
      throw ArgumentError.value(batchSize, 'batchSize', 'Must be positive');
    }
    if (maxAttempts <= 0) {
      throw ArgumentError.value(maxAttempts, 'maxAttempts', 'Must be positive');
    }
  }

  static const String _noAnswer = 'No answer from the server';

  final Outbox _outbox;
  final RemoteTransport _transport;
  final BackoffPolicy _backoff;

  /// The most mutations sent in one pass.
  final int batchSize;

  /// How many failed sends a mutation survives before it stays failed.
  final int maxAttempts;

  /// Sends one batch of pending mutations and records every result.
  ///
  /// If the transport throws something that is not a [TransportException],
  /// the batch is marked as failed and the error is rethrown, so nothing stays
  /// in flight.
  Future<PushReport> pushOnce() async {
    await _outbox.requeueFailed(maxAttempts: maxAttempts);

    final batch = await _outbox.claimPending(limit: batchSize);
    if (batch.isEmpty) return const PushReport();

    final results = await _send(batch);

    final accepted = <String>[];
    var rejected = 0;
    var failed = 0;
    var mostFailedSends = 0;

    for (final mutation in batch) {
      final result = results[mutation.id] ?? PushFailed(mutation.id, _noAnswer);

      switch (result) {
        case PushAccepted():
          accepted.add(mutation.id);
        case PushRejected(:final reason):
          await _outbox.markRejected(
            mutation.id,
            _orElse(reason, 'No reason given'),
          );
          rejected++;
        case PushFailed(:final error):
          await _outbox.markFailed(
            mutation.id,
            _orElse(error, 'No error given'),
          );
          failed++;
          final status = mutation.status;
          if (status is MutationInFlight) {
            mostFailedSends = max(mostFailedSends, status.attempts + 1);
          }
      }
    }

    if (accepted.isNotEmpty) await _outbox.markAcked(accepted);

    return PushReport(
      accepted: accepted.length,
      rejected: rejected,
      failed: failed,
      retryAfter: _backoff.delayFor(mostFailedSends),
    );
  }

  /// Sends [batch] and indexes the answers by mutation id.
  ///
  /// When an id comes twice, the first answer wins.
  Future<Map<String, PushResult>> _send(List<Mutation> batch) async {
    List<PushResult> results;
    try {
      results = await _transport.push(batch);
    } on TransportException catch (error) {
      results = [for (final m in batch) PushFailed(m.id, error.message)];
    } on Object catch (error) {
      for (final mutation in batch) {
        await _outbox.markFailed(mutation.id, 'Unexpected error: $error');
      }
      rethrow;
    }

    final byId = <String, PushResult>{};
    for (final result in results) {
      byId.putIfAbsent(result.mutationId, () => result);
    }
    return byId;
  }

  static String _orElse(String text, String fallback) =>
      text.trim().isEmpty ? fallback : text;
}
