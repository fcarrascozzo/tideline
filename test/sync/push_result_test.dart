import 'package:test/test.dart';
import 'package:tideline/tideline.dart';

import '../support/mutation_fixtures.dart';

void main() {
  group('PushAccepted', () {
    test('is equal when the id is the same', () {
      expect(PushAccepted(mutationId(1)), PushAccepted(mutationId(1)));
      expect(
        PushAccepted(mutationId(1)).hashCode,
        PushAccepted(mutationId(1)).hashCode,
      );
    });

    test('differs when the id differs', () {
      expect(PushAccepted(mutationId(1)), isNot(PushAccepted(mutationId(2))));
    });
  });

  group('PushRejected', () {
    test('is equal when the id and the reason are the same', () {
      expect(
        PushRejected(mutationId(1), 'invalid'),
        PushRejected(mutationId(1), 'invalid'),
      );
    });

    test('differs when the reason differs', () {
      expect(
        PushRejected(mutationId(1), 'invalid'),
        isNot(PushRejected(mutationId(1), 'forbidden')),
      );
    });
  });

  group('PushFailed', () {
    test('is equal when the id and the error are the same', () {
      expect(
        PushFailed(mutationId(1), 'timeout'),
        PushFailed(mutationId(1), 'timeout'),
      );
    });

    test('differs when the error differs', () {
      expect(
        PushFailed(mutationId(1), 'timeout'),
        isNot(PushFailed(mutationId(1), 'busy')),
      );
    });
  });

  test('different kinds are never equal, even with the same id', () {
    final id = mutationId(1);

    expect(PushAccepted(id), isNot(PushRejected(id, 'x')));
    expect(PushRejected(id, 'x'), isNot(PushFailed(id, 'x')));
  });

  test('a switch over the results needs no default', () {
    String label(PushResult result) => switch (result) {
      PushAccepted() => 'accepted',
      PushRejected(:final reason) => 'rejected: $reason',
      PushFailed(:final error) => 'failed: $error',
    };

    expect(label(PushAccepted(mutationId(1))), 'accepted');
    expect(label(PushRejected(mutationId(1), 'invalid')), 'rejected: invalid');
    expect(label(PushFailed(mutationId(1), 'timeout')), 'failed: timeout');
  });
}
