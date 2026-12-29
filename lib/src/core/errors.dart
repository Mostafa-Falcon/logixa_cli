/// Errors raised by the CLI engine itself (not by Dart Pub or the OS).
abstract class CliError implements Exception {
  /// Creates a CLI error with a stable [code] and human [message].
  const CliError(this.code, this.message);

  /// Stable machine code for the error.
  final String code;

  /// Human-readable explanation.
  final String message;

  @override
  String toString() => '$code: $message';
}

/// The command was invoked with invalid arguments or an unknown command.
class UsageError extends CliError {
  /// Creates a usage error.
  const UsageError(String message, {this.usage}) : super('usage', message);

  /// Command-specific usage text that may be shown to the user.
  final String? usage;
}

/// A required environment tool or SDK is missing or unsupported.
class EnvironmentError extends CliError {
  /// Creates an environment error.
  const EnvironmentError(String message, {this.tool})
    : super('unavailable', message);

  /// Name of the missing or unsupported tool.
  final String? tool;
}

/// The current directory is not the kind of project the command expects.
class ProjectError extends CliError {
  /// Creates a project error.
  const ProjectError(String message) : super('project', message);
}
