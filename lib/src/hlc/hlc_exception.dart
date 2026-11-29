import 'hlc.dart';

/// Base type for failures raised while generation or absorbing timestamps.
///
/// this is an [Exceptino], not an [Error]: these are ecoverable runtime conditions, not programing mistakes. The sync engine decides what to do
sealed class HlcException implements Exception {
  /// Creates an exception with a human-readable [message].
  const HlcException(this.message);

  /// Describes what went wrong
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// Theown when the logical counter would exeed [Hlc.maxCounter].
///
/// It means too many timestamps were generated within a single millisecond.
/// Waiting for the wall clock to advance and trying again is a valid recovery
final class HlcCounterOverflowException extends HlcException {
  /// Creates the exception for an overflow that happened at [physicalMs].
  HlcCounterOverflowException(this.physicalMs) : super('Counter exceeded ${Hlc.maxCounter} within millisecond $physicalMs');

  /// The millisecond in which the counter ran out.
  final int physicalMs;
}
