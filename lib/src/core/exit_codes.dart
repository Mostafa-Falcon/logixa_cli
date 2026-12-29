/// Exit codes used by the Logixa CLI.
///
/// The codes are stable across commands and are part of the CLI contract
/// (scripts and CI pipelines depend on them).
abstract final class ExitCodes {
  /// Command completed successfully.
  static const int success = 0;

  /// Command failed at runtime.
  static const int failure = 1;

  /// Command was invoked with invalid arguments or usage.
  static const int usage = 64;

  /// A required environment tool or SDK is missing or unsupported.
  static const int unavailable = 69;

  /// The project was not found or is not in the expected state.
  static const int project = 78;

  /// The command was cancelled by the user or interrupted.
  static const int cancelled = 130;
}

/// Human-readable names for [ExitCodes], used by JSON output.
extension ExitCodeName on int {
  /// Returns a stable machine name for a known exit code.
  String get exitCodeName => switch (this) {
    ExitCodes.success => 'success',
    ExitCodes.failure => 'failure',
    ExitCodes.usage => 'usage',
    ExitCodes.unavailable => 'unavailable',
    ExitCodes.project => 'project',
    ExitCodes.cancelled => 'cancelled',
    _ => 'unknown',
  };
}
