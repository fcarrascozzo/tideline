import 'package:collection/collection.dart';

import '../hlc/hlc.dart';
import 'mutation_status.dart';

/// What a [Mutation] does to its entity.
enum MutationOp {
  /// Creates the entity or replaces its whole record.
  upsert,

  /// Removes the entity.
  delete,
}

/// A local change waiting in the outbox to be sent to the server.
///
/// Immutable. Its [id] is generated once on the client and works as the
/// indempotency key: the server ignores a mutation id it already processed.
final class Mutation {
  /// Creates a mutation, checking every field.
  ///
  /// Throws an [ArgumentError] if [id] is not a UUID, if [entity] or
  /// [entityId] are invalid, or if [payload] does not match [op]: an
  /// [MutationOp.upsert] needs a payload and a [MutationOp.delete] has none.
  ///
  /// The [payload] is copied, so later changes to the original map do not
  /// affect the mutation. The copy is shallow.
  Mutation({
    required this.id,
    required this.entity,
    required this.entityId,
    required this.op,
    required Map<String, Object?>? payload,
    required this.hlc,
    required this.status,
  }) : payload = payload == null ? null : Map.unmodifiableOf(payload) {
    if (!_uuidPattern.hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'must be a uuid');
    }

    if (!_entityPattern.hasMatch(entity)) {
      throw ArgumentError.value(
        entity,
        'entity',
        'must match ${_entityPattern.pattern}',
      );
    }

    if (entityId.isEmpty || entityId.length > maxEntityIdLength) {
      throw ArgumentError.value(
        entityId,
        'entityId',
        'must have 1 to $maxEntityIdLength characters',
      );
    }

    switch (op) {
      case MutationOp.upsert when payload == null:
        throw ArgumentError.value(payload, 'payload', 'upsert needs a payload');
      case MutationOp.delete when payload != null:
        throw ArgumentError.value(payload, 'payload', 'delete has no payload');
      default:
    }
  }

  /// Creates a pending mutation that creates or replaces an entity.
  factory Mutation.upsert({
    required String id,
    required String entity,
    required String entityId,
    required Map<String, Object?> payload,
    required Hlc hlc,
  }) => Mutation(
    id: id,
    entity: entity,
    entityId: entityId,
    op: MutationOp.upsert,
    payload: payload,
    hlc: hlc,
    status: MutationPending(0),
  );

  /// Creates a pending mutation that removes an entity.
  factory Mutation.delete({
    required String id,
    required String entity,
    required String entityId,
    required Hlc hlc,
  }) => Mutation(
    id: id,
    entity: entity,
    entityId: entityId,
    op: MutationOp.delete,
    payload: null,
    hlc: hlc,
    status: MutationPending(0),
  );

  /// The longest [entity] name accepted.
  static const maxEntityLength = 64;

  /// The longest [entityId] accepted.
  static const maxEntityIdLength = 128;

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static final RegExp _entityPattern = RegExp(
    '^[a-z][a-z0-9_]{0,${maxEntityLength - 1}}\$',
  );

  static const DeepCollectionEquality _payloadEquality =
      DeepCollectionEquality();

  /// The idempotency key: a UUID generated on the client.
  final String id;

  /// The entity name, for example `task`.
  final String entity;

  /// The id of the changed record inside its [entity].
  final String entityId;

  /// What this mutation does
  final MutationOp op;

  /// The whole record for an upsert, or null for a delete. Unmodifiable.
  final Map<String, Object?>? payload;

  /// The timestamp of the moment the mutation was created.
  final Hlc hlc;

  /// Where the mutation is in its lifecycle.
  final MutationStatus status;

  @override
  bool operator ==(Object other) =>
      other is Mutation &&
      other.id == id &&
      other.entity == entity &&
      other.entityId == entityId &&
      other.op == op &&
      _payloadEquality.equals(other.payload, payload) &&
      other.hlc == hlc &&
      other.status == status;

  @override
  int get hashCode => Object.hash(
    id,
    entity,
    entityId,
    op,
    _payloadEquality.hash(payload),
    hlc,
    status,
  );
}
