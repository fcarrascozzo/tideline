import 'package:tideline/src/hlc/hlc.dart';
import 'package:tideline/src/mutation/mutation.dart';

/// A valid mutation id that depends only on [n].
String mutationId(int n) =>
    '018f3b7e-1c2d-7a4b-8c9d-${n.toString().padLeft(12, '0')}';

/// A pending upsert whose id and timestamp follow [n].
///
/// The timestamp counter is [n] unless [counter] is given, so a higher [n]
/// means a later mutation.
Mutation upsertMutation(
  int n, {
  String entity = 'task',
  String entityId = 't1',
  Map<String, Object?>? payload,
  int? counter,
}) => Mutation.upsert(
  id: mutationId(n),
  entity: entity,
  entityId: entityId,
  payload: payload ?? {'title': 'v$n'},
  hlc: Hlc(physicalMs: 1000, counter: counter ?? n, nodeId: 'device_1'),
);

/// A pending delete whose id and timestamp follow [n].
Mutation deleteMutation(
  int n, {
  String entity = 'task',
  String entityId = 't1',
}) => Mutation.delete(
  id: mutationId(n),
  entity: entity,
  entityId: entityId,
  hlc: Hlc(physicalMs: 1000, counter: n, nodeId: 'device_1'),
);
