import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

void main() {
  test('starts at 2 seconds after the first failure by default', () {
    expect(BackoffPolicy().delayFor(1), const Duration(seconds: 2));
  });

  test('doubles the wait with every failure', () {
    final policy = BackoffPolicy();

    expect(
      [for (var n = 1; n <= 4; n++) policy.delayFor(n)],
      [
        const Duration(seconds: 2),
        const Duration(seconds: 4),
        const Duration(seconds: 8),
        const Duration(seconds: 16),
      ],
    );
  });

  test('does not wait when nothing failed', () {
    expect(BackoffPolicy().delayFor(0), Duration.zero);
  });

  test('stops growing at the cap', () {
    expect(BackoffPolicy().delayFor(10), const Duration(minutes: 5));
  });

  test('does not overflow with a huge number of attempts', () {
    expect(BackoffPolicy().delayFor(5000), const Duration(minutes: 5));
  });

  test('uses the base and the cap it was given', () {
    final policy = BackoffPolicy(
      base: const Duration(milliseconds: 100),
      max: const Duration(milliseconds: 350),
    );

    expect(policy.delayFor(1), const Duration(milliseconds: 100));
    expect(policy.delayFor(2), const Duration(milliseconds: 200));
    expect(policy.delayFor(3), const Duration(milliseconds: 350));
  });

  test('rejects a negative number of attempts', () {
    expect(() => BackoffPolicy().delayFor(-1), throwsRangeError);
  });

  test('rejects a base that is not positive', () {
    expect(() => BackoffPolicy(base: Duration.zero), throwsArgumentError);
  });

  test('rejects a base shorter than one millisecond', () {
    expect(
      () => BackoffPolicy(base: const Duration(microseconds: 500)),
      throwsArgumentError,
    );
  });

  test('rejects a cap shorter than the base', () {
    expect(
      () => BackoffPolicy(
        base: const Duration(seconds: 10),
        max: const Duration(seconds: 5),
      ),
      throwsArgumentError,
    );
  });
}
