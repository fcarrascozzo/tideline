import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

void main() {
  test('starts as "nothing happened"', () {
    const report = PushReport();

    expect(report.accepted, 0);
    expect(report.rejected, 0);
    expect(report.failed, 0);
    expect(report.retryAfter, Duration.zero);
  });

  test('starts with no pending mutations left', () {
    expect(const PushReport().hasMorePending, isFalse);
  });

  test('differs when only hasMorePending differs', () {
    expect(
      const PushReport(accepted: 1, hasMorePending: true),
      isNot(const PushReport(accepted: 1)),
    );
    expect(
      const PushReport(accepted: 1, hasMorePending: true),
      const PushReport(accepted: 1, hasMorePending: true),
    );
  });

  test('is equal when every field is the same', () {
    const a = PushReport(
      accepted: 2,
      failed: 1,
      retryAfter: Duration(seconds: 2),
    );
    const b = PushReport(
      accepted: 2,
      failed: 1,
      retryAfter: Duration(seconds: 2),
    );

    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });

  test('differs when a field differs', () {
    expect(const PushReport(accepted: 1), isNot(const PushReport(rejected: 1)));
    expect(
      const PushReport(failed: 1, retryAfter: Duration(seconds: 2)),
      isNot(const PushReport(failed: 1, retryAfter: Duration(seconds: 4))),
    );
  });
}
