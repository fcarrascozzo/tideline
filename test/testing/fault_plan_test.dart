import 'package:test/test.dart';
import 'package:tideline/testing.dart';

void main() {
  test('the plan without faults never picks one', () {
    for (final roll in [0.0, 0.25, 0.5, 0.999]) {
      expect(FaultPlan.none.faultFor(roll), NetworkFault.none);
    }
  });

  test('a chance of 1 always picks that fault', () {
    expect(FaultPlan(dropRequest: 1).faultFor(0.999), NetworkFault.dropRequest);
    expect(FaultPlan(delay: 1).faultFor(0.999), NetworkFault.delay);
    expect(
      FaultPlan(dropResponse: 1).faultFor(0.999),
      NetworkFault.dropResponse,
    );
    expect(FaultPlan(duplicate: 1).faultFor(0.999), NetworkFault.duplicate);
  });

  test('the faults take consecutive slices of the roll, in order', () {
    final plan = FaultPlan(
      dropRequest: 0.1,
      delay: 0.2,
      dropResponse: 0.3,
      duplicate: 0.4,
    );

    expect(plan.faultFor(0.05), NetworkFault.dropRequest);
    expect(plan.faultFor(0.15), NetworkFault.delay);
    expect(plan.faultFor(0.45), NetworkFault.dropResponse);
    expect(plan.faultFor(0.8), NetworkFault.duplicate);
  });

  test('a roll past every slice means no fault', () {
    final plan = FaultPlan(dropRequest: 0.1, duplicate: 0.1);

    expect(plan.faultFor(0.5), NetworkFault.none);
  });

  test('a roll on the edge of a slice belongs to the next one', () {
    final plan = FaultPlan(dropRequest: 0.5, delay: 0.5);

    expect(plan.faultFor(0.5), NetworkFault.delay);
  });

  test('rejects a chance outside 0 to 1', () {
    expect(() => FaultPlan(dropRequest: -0.1), throwsArgumentError);
    expect(() => FaultPlan(dropResponse: 1.1), throwsArgumentError);
    expect(() => FaultPlan(duplicate: double.nan), throwsArgumentError);
  });

  test('rejects chances that add up to more than 1', () {
    expect(
      () => FaultPlan(dropRequest: 0.6, dropResponse: 0.6),
      throwsArgumentError,
    );
  });

  test('accepts chances that add up to exactly 1', () {
    expect(FaultPlan(dropRequest: 0.5, delay: 0.5).faultFor(0.1), isNotNull);
  });

  test('rejects a maximum delay that is not positive', () {
    expect(() => FaultPlan(maxDelay: Duration.zero), throwsArgumentError);
  });
}
