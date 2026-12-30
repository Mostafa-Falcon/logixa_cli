/// Cancellation token passed to every command.
///
/// Commands check [isCancelled] at safe points and stop early when the user
/// pressed Ctrl+C or the host cancelled the run.
class CancellationToken {
  /// Creates a token that is not cancelled yet.
  CancellationToken();

  bool _cancelled = false;

  /// Whether cancellation was requested.
  bool get isCancelled => _cancelled;

  /// Requests cancellation; idempotent.
  void cancel() => _cancelled = true;
}
