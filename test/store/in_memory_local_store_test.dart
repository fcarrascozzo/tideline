import 'package:tideline/src/store/in_memory_local_store.dart';

import '../support/local_store_contract.dart';

void main() {
  localStoreContract(
    'InMemoryLocalStore',
    (nodeId) => InMemoryLocalStore(nodeId: nodeId),
  );
}
