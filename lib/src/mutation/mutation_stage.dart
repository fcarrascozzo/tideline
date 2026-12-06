/// The lifecycle stage of a `Mutation`, without the data of each state.
///
/// It is the plain value an app or a database adapter uses to ask for the
/// mutations in some stage. The sealed `MutationStatus` still owns the data
/// that belongs to each state.
enum MutationStage {
  /// Waiting in the outbox to be sent.
  pending,

  /// Sent to the server, waiting for the answer.
  inFlight,

  /// Accepted by the server.
  acked,

  /// Permanently refused by the server.
  rejected,

  /// Failed while sending. It may go back to the queue.
  failed,
}
