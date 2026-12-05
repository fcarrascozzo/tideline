import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

void main() {
  test('is an Exception', () {
    expect(const TransportException('offline'), isA<Exception>());
  });

  test('puts the message in toString', () {
    expect(
      const TransportException('offline').toString(),
      'TransportException: offline',
    );
  });

  test('keeps the original cause', () {
    final cause = StateError('socket closed');

    expect(TransportException('offline', cause: cause).cause, same(cause));
    expect(const TransportException('offline').cause, isNull);
  });
}
