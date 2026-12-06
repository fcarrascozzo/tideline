import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

void main() {
  test('keeps both reports and waits as the push says', () {
    const report = SyncReport(
      push: PushReport(failed: 1, retryAfter: Duration(seconds: 2)),
      pull: PullReport(applied: 3, pages: 1),
    );

    expect(report.push.failed, 1);
    expect(report.pull.applied, 3);
    expect(report.retryAfter, const Duration(seconds: 2));
  });

  test('says there are pending mutations as the push does', () {
    const more = SyncReport(
      push: PushReport(accepted: 50, hasMorePending: true),
      pull: PullReport(),
    );
    const done = SyncReport(push: PushReport(), pull: PullReport());

    expect(more.hasMorePending, isTrue);
    expect(done.hasMorePending, isFalse);
  });

  test('is equal when both reports are, and differs otherwise', () {
    const a = SyncReport(push: PushReport(accepted: 1), pull: PullReport());
    const b = SyncReport(push: PushReport(accepted: 1), pull: PullReport());

    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(const SyncReport(push: PushReport(), pull: PullReport())));
  });
}
