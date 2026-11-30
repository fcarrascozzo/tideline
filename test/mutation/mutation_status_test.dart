import 'package:test/test.dart';
import 'package:tideline/src/mutation/mutation_status.dart';

void main() {
  group('MutationPending', () {
    test('keeps attempts', () {
      expect(MutationPending(2).attempts, 2);
    });

    test('rejects negative attempts', () {
      expect(() => MutationPending(-1), throwsA(isA<RangeError>()));
    });

    test('is equal when attempts are equal', () {
      expect(MutationPending(1), MutationPending(1));
      expect(MutationPending(1).hashCode, MutationPending(1).hashCode);
      expect(MutationPending(1), isNot(MutationPending(2)));
    });
  });

  group('MutationInFlight', () {
    test('rejects negative attempts', () {
      expect(() => MutationInFlight(-1), throwsA(isA<RangeError>()));
    });

    test('is different from pending with the same attempts', () {
      expect(MutationInFlight(1), isNot(MutationPending(1)));
    });

    test('is equal when attempts are equal', () {
      expect(MutationInFlight(1), MutationInFlight(1));
      expect(MutationInFlight(1).hashCode, MutationInFlight(1).hashCode);
      expect(MutationInFlight(1), isNot(MutationInFlight(2)));
    });
  });

  group('MutationAcked', () {
    test('instances are equal', () {
      expect(const MutationAcked(), const MutationAcked());
      expect(const MutationAcked().hashCode, const MutationAcked().hashCode);
    });
  });

  group('MutationRejected', () {
    test('rejects an empty reason', () {
      expect(() => MutationRejected(''), throwsArgumentError);
    });

    test('is equal when reasons are equal', () {
      expect(MutationRejected('invalid'), MutationRejected('invalid'));
      expect(MutationRejected('a'), isNot(MutationRejected('b')));
    });
  });

  group('MutationFailed', () {
    test('rejects negative attempts', () {
      expect(() => MutationFailed(-1, 'timeout'), throwsA(isA<RangeError>()));
    });

    test('rejects an empty error', () {
      expect(() => MutationFailed(1, ''), throwsArgumentError);
    });

    test('is equal when attempts and error are equal', () {
      expect(MutationFailed(1, 'timeout'), MutationFailed(1, 'timeout'));
      expect(MutationFailed(1, 'a'), isNot(MutationFailed(2, 'a')));
      expect(MutationFailed(1, 'a'), isNot(MutationFailed(1, 'b')));
    });
  });

  test('a switch over the status needs no default', () {
    String label(MutationStatus status) => switch (status) {
      MutationPending() => 'pending',
      MutationInFlight() => 'inFlight',
      MutationAcked() => 'acked',
      MutationRejected() => 'rejected',
      MutationFailed() => 'failed',
    };

    expect(label(const MutationAcked()), 'acked');
    expect(label(MutationFailed(1, 'x')), 'failed');
  });
}
