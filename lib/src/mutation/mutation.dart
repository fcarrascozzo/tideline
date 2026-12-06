import 'package:collection/collection.dart';

import '../hlc/hlc.dart';
import 'json_payload.dart';
import 'mutation_stage.dart';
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
/// idempotency key: the server ignores a mutation id it already processed.
final class Mutation {
  /// Creates a mutation, checking every field.
  ///
  /// Throws an [ArgumentError] if [id] is not a UUID, if [entity] or
  /// [entityId] are invalid, or if [payload] does not match [op]: a
  /// [MutationOp.upsert] needs a payload and a [MutationOp.delete] has none.
  ///
  /// The [payload] is copied in depth and made unmodifiable, so later changes
  /// to the original map or to anything inside it do not affect the mutation.
  /// A value that JSON cannot carry, such as a [DateTime], makes this throw an
  /// [ArgumentError].
  Mutation({
    required this.id,
    required this.entity,
    required this.entityId,
    required this.op,
    required Map<String, Object?>? payload,
    required this.hlc,
    required this.status,
  }) : payload = payload == null ? null : freezeJsonMap(payload) {
    if (!_uuidPattern.hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'must be a lowercase UUID');
    }

    if (!_entityPattern.hasMatch(entity)) {
      throw ArgumentError.value(
        entity,
        'entity',
        'must match ${_entityPattern.pattern}',
      );
    }

    if (entityId.isEmpty ||
        entityId.length > maxEntityIdLength ||
        entityId.trim().isEmpty ||
        _controlCharacters.hasMatch(entityId)) {
      throw ArgumentError.value(
        entityId,
        'entityId',
        'must have 1 to $maxEntityIdLength characters, no control characters '
            'and not only spaces',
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

  /// Copies a mutation that was already checked, with no validation and no
  /// copy of the payload, which is already unmodifiable.
  Mutation._checked({
    required this.id,
    required this.entity,
    required this.entityId,
    required this.op,
    required this.payload,
    required this.hlc,
    required this.status,
  });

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

  /// Reads a mutation from its transport form, as built by [toJson].
  ///
  /// The result is always [MutationPending] with zero attempts, because the
  /// transport form carries no status. A missing field, a field of the wrong
  /// type, an unknown `op` or any invalid value throws a [FormatException].
  factory Mutation.fromJson(Map<String, Object?> json) {
    final opName = _read<String>(json, 'op');
    final op = MutationOp.values.asNameMap()[opName];
    if (op == null) {
      throw FormatException('Unknown op "$opName"');
    }

    final rawPayload = json['payload'];
    if (rawPayload != null && rawPayload is! Map<String, Object?>) {
      throw FormatException(
        'Field "payload" must be a map, got ${rawPayload.runtimeType}',
      );
    }

    final id = _read<String>(json, 'id');
    final entity = _read<String>(json, 'entity');
    final entityId = _read<String>(json, 'entityId');
    final hlc = Hlc.parse(_read<String>(json, 'hlc'));

    try {
      return Mutation(
        id: id,
        entity: entity,
        entityId: entityId,
        op: op,
        payload: rawPayload as Map<String, Object?>?,
        hlc: hlc,
        status: MutationPending(0),
      );
    } on ArgumentError catch (error) {
      throw FormatException('Invalid mutation: ${error.message}');
    }
  }

  /// The transport form sent to the server.
  ///
  /// It carries no status and no attempts, because those are local to the
  /// device. A delete has no `payload` key.
  Map<String, Object?> toJson() => {
    'id': id,
    'entity': entity,
    'entityId': entityId,
    'op': op.name,
    'payload': ?payload,
    'hlc': hlc.encode(),
  };

  /// The longest [entity] name accepted.
  static const maxEntityLength = 64;

  /// The longest [entityId] accepted.
  static const maxEntityIdLength = 128;

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  static final RegExp _entityPattern = RegExp(
    '^[a-z][a-z0-9_]{0,${maxEntityLength - 1}}\$',
  );

  static final RegExp _controlCharacters = RegExp(r'[\x00-\x1F\x7F]');

  static const DeepCollectionEquality _payloadEquality =
      DeepCollectionEquality();

  /// The idempotency key: a UUID generated on the client.
  final String id;

  /// The entity name, for example `task`.
  final String entity;

  /// The id of the changed record inside its [entity].
  final String entityId;

  /// What this mutation does.
  final MutationOp op;

  /// The whole record for an upsert, or null for a delete. Unmodifiable.
  final Map<String, Object?>? payload;

  /// The timestamp of the moment the mutation was created.
  final Hlc hlc;

  /// Where the mutation is in its lifecycle.
  final MutationStatus status;

  /// The stage of [status], without its data.
  MutationStage get stage => switch (status) {
    MutationPending() => MutationStage.pending,
    MutationInFlight() => MutationStage.inFlight,
    MutationAcked() => MutationStage.acked,
    MutationRejected() => MutationStage.rejected,
    MutationFailed() => MutationStage.failed,
  };

  /// Starts sending a pending mutation.
  ///
  /// Throws a [StateError] unless the mutation is [MutationPending].
  Mutation markInFlight() => switch (status) {
    MutationPending(:final attempts) => _withStatus(MutationInFlight(attempts)),
    _ => throw _invalidTransition('markInFlight'),
  };

  /// Records that the server accepted the mutation. Terminal.
  ///
  /// Throws a [StateError] unless the mutation is [MutationInFlight].
  Mutation markAcked() => switch (status) {
    MutationInFlight() => _withStatus(const MutationAcked()),
    _ => throw _invalidTransition('markAcked'),
  };

  /// Records that the server permanently refused the mutation. Terminal.
  ///
  /// Throws a [StateError] unless the mutation is [MutationInFlight], and an
  /// [ArgumentError] if [reason] is empty.
  Mutation markRejected(String reason) => switch (status) {
    MutationInFlight() => _withStatus(MutationRejected(reason)),
    _ => throw _invalidTransition('markRejected'),
  };

  /// Records a technical failure while sending, counting that send as one more
  /// attempt.
  ///
  /// Throws a [StateError] unless the mutation is [MutationInFlight], and an
  /// [ArgumentError] if [error] is empty.
  Mutation markFailed(String error) => switch (status) {
    MutationInFlight(:final attempts) => _withStatus(
      MutationFailed(attempts + 1, error),
    ),
    _ => throw _invalidTransition('markFailed'),
  };

  /// Puts an in-flight mutation back in the queue with one more attempt.
  ///
  /// Throws a [StateError] unless the mutation is [MutationInFlight].
  Mutation retry() => switch (status) {
    MutationInFlight(:final attempts) => _withStatus(
      MutationPending(attempts + 1),
    ),
    _ => throw _invalidTransition('retry'),
  };

  /// Puts a failed mutation back in the queue.
  ///
  /// The attempts are reset to zero, unless [keepAttempts] is true. Keeping
  /// them preserves the count of failed sends, so a retry limit still works.
  ///
  /// Throws a [StateError] unless the mutation is [MutationFailed].
  Mutation requeue({bool keepAttempts = false}) => switch (status) {
    MutationFailed(:final attempts) => _withStatus(
      MutationPending(keepAttempts ? attempts : 0),
    ),
    _ => throw _invalidTransition('requeue'),
  };

  Mutation _withStatus(MutationStatus next) => Mutation._checked(
    id: id,
    entity: entity,
    entityId: entityId,
    op: op,
    payload: payload,
    hlc: hlc,
    status: next,
  );

  static T _read<T>(Map<String, Object?> json, String key) {
    final value = json[key];

    if (value is! T) {
      throw FormatException('Field "$key" must be a $T, got $value');
    }

    return value;
  }

  StateError _invalidTransition(String transition) =>
      StateError('Cannot $transition a mutation that is ${status.runtimeType}');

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
