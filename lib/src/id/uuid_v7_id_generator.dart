import 'dart:math';

import 'package:uuid/data.dart';
import 'package:uuid/uuid.dart';

import '../clock.dart';
import '../hlc/hlc.dart';
import 'id_generator.dart';

/// Generates version 7 UUIDs, which start with the time and so sort by age.
///
/// The time comes from a [Clock] and the random part from a [Random], so tests
/// can control both. By default the random part is cryptographically secure.
///
/// Two ids made in the same millisecond have no guaranteed order between them.
/// That is fine for mutations: their order comes from the [Hlc], and the id
/// only has to be unique.
final class UuidV7IdGenerator implements IdGenerator {
  /// Creates a generator that reads the time from [clock].
  ///
  /// Pass [random] to make the random part repeatable in tests.
  UuidV7IdGenerator({required Clock clock, Random? random})
    : _clock = clock,
      _random = random ?? Random.secure();

  static const Uuid _uuid = Uuid();

  /// The number of random bytes a version 7 UUID takes after the time.
  static const int _randomByteCount = 10;

  final Clock _clock;
  final Random _random;

  /// Returns a new UUID version 7.
  ///
  /// Throws a [RangeError] if the clock reading does not fit in 48 bits.
  @override
  String next() {
    final nowMs = _clock.nowMs();
    RangeError.checkValueInInterval(nowMs, 0, Hlc.maxPhysicalMs, 'clock');

    final randomBytes = List<int>.generate(
      _randomByteCount,
      (_) => _random.nextInt(256),
    );

    return _uuid.v7(config: V7Options(nowMs, randomBytes));
  }
}
