import 'hlc.dart';

/// Base type for failures raised while generating or absorbing timestamps.
///
/// This is an [Exception], not an [Error]: these are recoverable runtime
/// conditions, not programming mistakes. The sync engine decides what to do.
sealed class HlcException implements Exception {
  /// Creates an exception with a human-readable [message].
  const HlcException(this.message);

  /// Describes what went wrong.
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// Thrown when the logical counter would exceed [Hlc.maxCounter].
///
/// It means too many timestamps were generated within a single millisecond.
/// Waiting for the wall clock to advance and trying again is a valid recovery.
final class HlcCounterOverflowException extends HlcException {
  /// Creates the exception for an overflow that happened at [physicalMs].
  HlcCounterOverflowException(this.physicalMs)
    : super(
        'Counter exceeded ${Hlc.maxCounter} within millisecond $physicalMs',
      );

  /// The millisecond in which the counter ran out.
  final int physicalMs;
}

/// Thrown when a received timestamp is too far ahead of the local wall clock.
///
/// Accepting it would drag every device's clock into the future, because a
/// hybrid logical clock always adopts the largest time it sees.
final class HlcDriftException extends HlcException {
  /// Creates the exception for a [remotePhysicalMs] that is beyond [maxDrift]
  /// from [localPhysicalMs].
  HlcDriftException({
    required this.remotePhysicalMs,
    required this.localPhysicalMs,
    required this.maxDrift,
  }) : super(
         'Remote timestamp is ${remotePhysicalMs - localPhysicalMs} ms ahead '
         'of the local clock (limit: ${maxDrift.inMilliseconds} ms)',
       );

  /// The physical time carried by the rejected timestamp.
  final int remotePhysicalMs;

  /// The local wall-clock reading when the timestamp was received.
  final int localPhysicalMs;

  /// The largest difference that would have been accepted.
  final Duration maxDrift;
}
