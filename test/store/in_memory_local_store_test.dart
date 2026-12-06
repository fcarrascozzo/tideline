import 'package:test/test.dart';
import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/store/conflict_resolver.dart';
import 'package:tideline/src/store/in_memory_local_store.dart';

import '../support/local_store_contract.dart';

/// A resolver that accepts every write, whatever its stamp.
final class _AlwaysIncoming implements ConflictResolver {
  @override
  bool incomingWins({required Hlc? current, required Hlc incoming}) => true;
}

void main() {
  localStoreContract(
    'InMemoryLocalStore',
    (nodeId) => InMemoryLocalStore(nodeId: nodeId),
  );

  test('uses the resolver it was given', () async {
    final store = InMemoryLocalStore(
      nodeId: 'device_1',
      resolver: _AlwaysIncoming(),
    );
    final newer = Hlc(physicalMs: 1000, counter: 2, nodeId: 'device_1');
    final older = Hlc(physicalMs: 1000, counter: 1, nodeId: 'device_1');

    await store.put('task', 't1', {'title': 'new'}, hlc: newer);
    final accepted = await store.put('task', 't1', {
      'title': 'old',
    }, hlc: older);

    expect(accepted, isTrue);
    expect(await store.recordOf('task', 't1'), {'title': 'old'});
  });
}
