import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

void main() {
  test('starts as "nothing happened"', () {
    const report = PullReport();

    expect(report.applied, 0);
    expect(report.pages, 0);
  });

  test('is equal when every field is the same, and differs otherwise', () {
    expect(
      const PullReport(applied: 2, pages: 1),
      const PullReport(applied: 2, pages: 1),
    );
    expect(
      const PullReport(applied: 2, pages: 1).hashCode,
      const PullReport(applied: 2, pages: 1).hashCode,
    );
    expect(
      const PullReport(applied: 2, pages: 1),
      isNot(const PullReport(applied: 2, pages: 2)),
    );
  });
}
