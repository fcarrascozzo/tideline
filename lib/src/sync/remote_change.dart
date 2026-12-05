import 'package:collection/collection.dart';

import '../hlc/hlc.dart';
import '../mutation/json_payload.dart';
import '../mutation/mutation.dart' show MutationOp;

/// One change the server reports, to be applied on this device.
final class RemoteChange {
  /// Creates a change.
  ///
  /// Throws an [ArgumentError] if [payload] does not match [op]: an upsert
  /// needs a payload and a delete has none. A payload with a value that JSON
  /// cannot carry also throws an [ArgumentError].
  ///
  /// The [payload] is copied in depth and made unmodifiable.
  RemoteChange({
    required this.entity,
    required this.entityId,
    required this.op,
    required Map<String, Object?>? payload,
    required this.hlc,
  }) : payload = payload == null ? null : freezeJsonMap(payload) {
    switch (op) {
      case MutationOp.upsert when payload == null:
        throw ArgumentError.value(payload, 'payload', 'upsert needs a payload');
      case MutationOp.delete when payload != null:
        throw ArgumentError.value(payload, 'payload', 'delete has no payload');
      default:
    }
  }

  static const DeepCollectionEquality _payloadEquality =
      DeepCollectionEquality();

  /// The entity name, for example `task`.
  final String entity;

  /// The id of the changed record inside its [entity].
  final String entityId;

  /// What the change does.
  final MutationOp op;

  /// The whole record for an upsert, or null for a delete. Unmodifiable.
  final Map<String, Object?>? payload;

  /// The timestamp the server gave to this change.
  final Hlc hlc;

  @override
  bool operator ==(Object other) =>
      other is RemoteChange &&
      other.entity == entity &&
      other.entityId == entityId &&
      other.op == op &&
      _payloadEquality.equals(other.payload, payload) &&
      other.hlc == hlc;

  @override
  int get hashCode =>
      Object.hash(entity, entityId, op, _payloadEquality.hash(payload), hlc);

  @override
  String toString() => 'RemoteChange($op $entity/$entityId at $hlc)';
}
