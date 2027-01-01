import 'package:logixa_cli/src/core/cancellation.dart';
import 'package:logixa_cli/src/core/change_mode.dart';
import 'package:logixa_cli/src/core/cli_log.dart';
import 'package:logixa_cli/src/core/output.dart';
import 'package:logixa_cli/src/environment/environment.dart';
import 'package:logixa_cli/src/registry/registry.dart';

/// Everything a command needs, captured once per invocation.
class CliContext {
  /// Creates a command context.
  const CliContext({
    required this.workingDirectory,
    required this.output,
    required this.settings,
    required this.environment,
    required this.registry,
    required this.cancellation,
    required this.mode,
    required this.verbose,
    required this.log,
  });

  /// Directory the command operates on (usually the current directory).
  final String workingDirectory;

  /// Output sink the command must write to.
  final OutputSink output;

  /// Effective configuration for this invocation.
  final CliSettings settings;

  /// Host environment probe (Dart/Flutter versions, OS, project type).
  final HostEnvironment environment;

  /// Embedded Logixa registry snapshot.
  final LogixaRegistry registry;

  /// Cancellation token for long-running commands.
  final CancellationToken cancellation;

  /// Whether the command may write changes to disk.
  final ChangeMode mode;

  /// Whether verbose diagnostics are enabled.
  final bool verbose;

  /// Structured log for this invocation. Every record stays in memory and is
  /// never printed unless `--verbose` is on.
  final CliLog log;
}

/// Effective configuration for one CLI invocation.
class CliSettings {
  /// Creates invocation settings.
  const CliSettings({
    this.json = false,
    this.verbose = false,
    this.color = true,
    this.offline = false,
  });

  /// Whether `--json` was requested.
  final bool json;

  /// Whether `--verbose` was requested.
  final bool verbose;

  /// Whether ANSI colors are allowed.
  final bool color;

  /// Whether network access must be avoided.
  final bool offline;
}
