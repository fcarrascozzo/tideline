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

  test('starts with no rejections', () {
    expect(const PushReport().rejections, isEmpty);
  });

  test('counts the rejections', () {
    const report = PushReport(
      rejections: [PushRejected('a', 'no'), PushRejected('b', 'bad')],
    );

    expect(report.rejected, 2);
  });

  test('is equal when the rejections are equal, and differs otherwise', () {
    const one = PushReport(rejections: [PushRejected('a', 'no')]);

    expect(one, const PushReport(rejections: [PushRejected('a', 'no')]));
    expect(
      one.hashCode,
      const PushReport(rejections: [PushRejected('a', 'no')]).hashCode,
    );
    expect(one, isNot(const PushReport(rejections: [PushRejected('a', 'x')])));
    expect(one, isNot(const PushReport(rejections: [PushRejected('b', 'no')])));
    expect(
      one,
      isNot(
        const PushReport(
          rejections: [PushRejected('a', 'no'), PushRejected('b', 'no')],
        ),
      ),
    );
  });

  test('shows the rejections in toString', () {
    const report = PushReport(rejections: [PushRejected('a', 'no')]);

    expect(report.toString(), contains('PushRejected(a, no)'));
  });

  test('differs when a field differs', () {
    expect(
      const PushReport(accepted: 1),
      isNot(const PushReport(rejections: [PushRejected('a', 'no')])),
    );
    expect(
      const PushReport(failed: 1, retryAfter: Duration(seconds: 2)),
      isNot(const PushReport(failed: 1, retryAfter: Duration(seconds: 4))),
    );
  });
}
