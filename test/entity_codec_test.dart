import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/mutation/mutation.dart';

import 'support/task.dart';

void main() {
  const codec = TaskCodec();
  final task = Task(id: 't1', title: 'Buy milk', done: true);

  test('decode undoes encode', () {
    expect(codec.decode(codec.encode(task)), task);
  });

  test('idOf returns the id of the record', () {
    expect(codec.idOf(task), 't1');
  });

  test('decode rejects a map with missing or wrong fields', () {
    final bad = <Map<String, Object?>>[
      {'title': 'x', 'done': false},
      {'id': 't1', 'done': false},
      {'id': 't1', 'title': 'x'},
      {'id': 1, 'title': 'x', 'done': false},
      {'id': 't1', 'title': 2, 'done': false},
      {'id': 't1', 'title': 'x', 'done': 'yes'},
    ];

    for (final map in bad) {
      expect(() => codec.decode(map), throwsFormatException, reason: '$map');
    }
  });

  test('a mutation built from the codec carries the entity through JSON', () {
    final mutation = Mutation.upsert(
      id: '018f3b7e-1c2d-7a4b-8c9d-0123456789ab',
      entity: codec.entity,
      entityId: codec.idOf(task),
      payload: codec.encode(task),
      hlc: Hlc(physicalMs: 1000, counter: 0, nodeId: 'device_1'),
    );

    final received = Mutation.fromJson(mutation.toJson());

    expect(codec.decode(received.payload!), task);
  });
}
