/// What the simulated network does to one call.
enum NetworkFault {
  /// The call goes through untouched.
  none,

  /// The request is lost. The server never sees it.
  dropRequest,

  /// The server handles the request, but the answer is lost.
  dropResponse,

  /// The server receives the request twice.
  duplicate,

  /// The request is held and reaches the server later. The caller gives up.
  delay,
}

/// How often each fault hits a call, as a chance from 0 to 1.
///
/// Every call has one outcome at most, so the chances add up to 1 or less.
final class FaultPlan {
  /// Creates a plan. Everything defaults to "no fault".
  ///
  /// Throws an [ArgumentError] if a chance is not between 0 and 1, if the
  /// chances add up to more than 1, or if [maxDelay] is not positive.
  FaultPlan({
    this.dropRequest = 0,
    this.dropResponse = 0,
    this.duplicate = 0,
    this.delay = 0,
    this.maxDelay = const Duration(seconds: 30),
  }) {
    _requireChance(dropRequest, 'dropRequest');
    _requireChance(dropResponse, 'dropResponse');
    _requireChance(duplicate, 'duplicate');
    _requireChance(delay, 'delay');

    if (dropRequest + dropResponse + duplicate + delay > 1) {
      throw ArgumentError('The chances of the faults must add up to 1 or less');
    }

    if (maxDelay <= Duration.zero) {
      throw ArgumentError.value(maxDelay, 'maxDelay', 'Must be positive');
    }
  }

  /// A plan with no faults at all.
  static final FaultPlan none = FaultPlan();

  /// The chance that the request is lost.
  final double dropRequest;

  /// The chance that the answer is lost after the server handled the request.
  final double dropResponse;

  /// The chance that the server receives the request twice.
  final double duplicate;

  /// The chance that the request is held and arrives late.
  final double delay;

  /// The longest a held request waits before it reaches the server.
  final Duration maxDelay;

  /// The fault for a [roll] between 0, inclusive, and 1, exclusive.
  ///
  /// The faults take consecutive slices of the range, in the order they are
  /// declared in this class. A roll past all of them means no fault.
  NetworkFault faultFor(double roll) {
    var edge = dropRequest;
    if (roll < edge) return NetworkFault.dropRequest;

    edge += delay;
    if (roll < edge) return NetworkFault.delay;

    edge += dropResponse;
    if (roll < edge) return NetworkFault.dropResponse;

    edge += duplicate;
    if (roll < edge) return NetworkFault.duplicate;

    return NetworkFault.none;
  }

  static void _requireChance(double value, String name) {
    if (!(value >= 0 && value <= 1)) {
      throw ArgumentError.value(value, name, 'Must be between 0 and 1');
    }
  }
}
