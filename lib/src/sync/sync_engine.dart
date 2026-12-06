import 'dart:math' show max;

import '../hlc/hlc_clock.dart';
import '../mutation/mutation.dart';
import '../mutation/mutation_stage.dart';
import '../mutation/mutation_status.dart';
import '../store/outbox.dart';
import '../store/record_store.dart';
import 'backoff_policy.dart';
import 'pull_report.dart';
import 'push_report.dart';
import 'push_result.dart';
import 'remote_transport.dart';
import 'sync_report.dart';
import 'transport_exception.dart';

/// Runs the sync cycle between an [Outbox] and a [RemoteTransport].
///
/// It never schedules anything: the app calls it and waits as long as the
/// report says.
final class SyncEngine {
  /// Creates an engine.
  ///
  /// Throws an [ArgumentError] if [batchSize], [maxAttempts] or [pageSize] is
  /// not positive.
  SyncEngine({
    required Outbox outbox,
    required RecordStore records,
    required HlcClock clock,
    required RemoteTransport transport,
    BackoffPolicy? backoff,
    this.batchSize = 50,
    this.maxAttempts = 5,
    this.pageSize = 100,
    this.purgeAcked = true,
  }) : _outbox = outbox,
       _records = records,
       _clock = clock,
       _transport = transport,
       _backoff = backoff ?? BackoffPolicy() {
    if (batchSize <= 0) {
      throw ArgumentError.value(batchSize, 'batchSize', 'Must be positive');
    }
    if (maxAttempts <= 0) {
      throw ArgumentError.value(maxAttempts, 'maxAttempts', 'Must be positive');
    }
    if (pageSize <= 0) {
      throw ArgumentError.value(pageSize, 'pageSize', 'Must be positive');
    }
  }

  static const String _noAnswer = 'No answer from the server';

  final Outbox _outbox;
  final RecordStore _records;
  final HlcClock _clock;
  final RemoteTransport _transport;
  final BackoffPolicy _backoff;

  /// The most mutations sent in one pass.
  final int batchSize;

  /// How many failed sends a mutation survives before it stays failed.
  final int maxAttempts;

  /// The most changes asked for in one pull page.
  final int pageSize;

  /// Whether [pushOnce] removes the mutations the server accepted.
  ///
  /// The server already has them, so keeping them only grows the outbox. Pass
  /// false to keep them, for example to audit what was sent.
  final bool purgeAcked;

  /// Recovers the mutations a crash left in flight.
  ///
  /// Call it once when the app starts, before the first pass, and never while
  /// a pass is running. Each one counts as a failed send, so it respects
  /// [maxAttempts].
  Future<void> recoverOrphans() =>
      _outbox.requeueOrphans(maxAttempts: maxAttempts);

  /// Runs one full pass: [pushOnce] and then [pullOnce].
  ///
  /// If the push throws, the pull does not run. If the pull throws, the push
  /// is already recorded. The engine does not stop two passes from running at
  /// the same time, but that is safe: a mutation is never claimed twice, and
  /// applying a page twice ends in the same records.
  Future<SyncReport> syncOnce() async {
    final push = await pushOnce();
    final pull = await pullOnce();
    return SyncReport(push: push, pull: pull);
  }

  /// Sends one batch of pending mutations and records every result.
  ///
  /// It first saves the last timestamp of the clock in the sync state, so the
  /// timestamps of the mutations about to be sent survive a restart.
  ///
  /// If the transport throws something that is not a [TransportException],
  /// the batch is marked as failed and the error is rethrown, so nothing stays
  /// in flight.
  ///
  /// When [purgeAcked] is true, the accepted mutations are then removed from
  /// the outbox. The report lists the rejected mutations with their reasons,
  /// and says if pending mutations are left, so the app knows whether to call
  /// again.
  Future<PushReport> pushOnce() async {
    await _saveClock();
    await _outbox.requeueFailed(maxAttempts: maxAttempts);

    final batch = await _outbox.claimPending(limit: batchSize);
    if (batch.isEmpty) return const PushReport();

    final results = await _send(batch);

    final accepted = <String>[];
    final rejections = <PushRejected>[];
    var failed = 0;
    var mostFailedSends = 0;

    for (final mutation in batch) {
      final result = results[mutation.id] ?? PushFailed(mutation.id, _noAnswer);

      switch (result) {
        case PushAccepted():
          accepted.add(mutation.id);
        case PushRejected(:final reason):
          final shownReason = _orElse(reason, 'No reason given');
          await _outbox.markRejected(mutation.id, shownReason);
          rejections.add(PushRejected(mutation.id, shownReason));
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

    if (accepted.isNotEmpty) {
      await _outbox.markAcked(accepted);
      if (purgeAcked) await _outbox.purgeAcked();
    }

    final counts = await _outbox.counts();

    return PushReport(
      accepted: accepted.length,
      rejections: List.unmodifiable(rejections),
      failed: failed,
      retryAfter: _backoff.delayFor(mostFailedSends),
      hasMorePending: counts[MutationStage.pending]! > 0,
    );
  }

  /// Fetches every page of remote changes after the saved cursor and applies
  /// them to the record store.
  ///
  /// For each page it first absorbs every timestamp in the clock, so a page
  /// with a timestamp too far ahead is not applied at all. Then it applies the
  /// changes and saves the new cursor. A change that loses to a newer write
  /// the device already holds is skipped and not counted. A page applied
  /// twice, after a crash, ends in the same records.
  ///
  /// A [TransportException] or an [HlcException] goes up to the caller, and the
  /// cursor stays where the last good page left it. Throws a [StateError] if
  /// the server says there is more but does not move the cursor.
  ///
  /// An [HlcDriftException] means a timestamp from the server is too far ahead
  /// of the device clock: the device clock is wrong, or the server issued a
  /// timestamp in the future. The cursor does not move, so every pull fails
  /// until one of the two is fixed. Nothing is lost, so the app should tell
  /// the user instead of retrying in a loop.
  Future<PullReport> pullOnce() async {
    var state = await _outbox.loadState();
    var applied = 0;
    var pages = 0;

    while (true) {
      final page = await _transport.pull(cursor: state.cursor, limit: pageSize);

      if (page.hasMore && page.nextCursor == state.cursor) {
        throw StateError(
          'The server has more changes but did not move the cursor '
          '${page.nextCursor}',
        );
      }

      for (final change in page.changes) {
        _clock.receive(change.hlc);
      }

      for (final change in page.changes) {
        final accepted = switch (change.op) {
          MutationOp.upsert => await _records.put(
            change.entity,
            change.entityId,
            change.payload!,
            hlc: change.hlc,
          ),
          MutationOp.delete => await _records.remove(
            change.entity,
            change.entityId,
            hlc: change.hlc,
          ),
        };

        if (accepted) applied++;
      }

      state = state.copyWith(cursor: page.nextCursor, lastHlc: _clock.last);
      await _outbox.saveState(state);

      pages++;

      if (!page.hasMore) return PullReport(applied: applied, pages: pages);
    }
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

  /// Saves the last timestamp of the clock in the sync state, if it changed.
  Future<void> _saveClock() async {
    final state = await _outbox.loadState();
    if (state.lastHlc == _clock.last) return;

    await _outbox.saveState(state.copyWith(lastHlc: _clock.last));
  }

  static String _orElse(String text, String fallback) =>
      text.trim().isEmpty ? fallback : text;
}
