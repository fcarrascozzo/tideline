/// What one pull did.
final class PullReport {
  /// Creates a report. Everything defaults to "nothing happened".
  const PullReport({this.applied = 0, this.pages = 0});

  /// How many remote changes the record store accepted.
  ///
  /// A change that lost to a newer write on this device does not count.
  final int applied;

  /// How many pages were fetched from the server.
  final int pages;

  @override
  bool operator ==(Object other) =>
      other is PullReport && other.applied == applied && other.pages == pages;

  @override
  int get hashCode => Object.hash(applied, pages);

  @override
  String toString() => 'PullReport(applied: $applied, pages: $pages)';
}
