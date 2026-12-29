import 'dart:io';

import 'package:logixa_cli/src/core/change_mode.dart';
import 'package:logixa_cli/src/core/context.dart';
import 'package:logixa_cli/src/core/exit_codes.dart';

/// Result of running one command.
class CommandResult {
  /// Creates a command result.
  const CommandResult({required this.exitCode, this.changed = false});

  /// A successful result that did not modify anything.
  const CommandResult.ok({this.changed = false}) : exitCode = ExitCodes.success;

  /// Stable exit code for the process.
  final int exitCode;

  /// Whether the command wrote changes to disk.
  final bool changed;
}

/// Contract every Logixa CLI command implements.
///
/// Commands never print directly: they write through [CliContext.output],
/// which is how `--json`, `--verbose`, and test capture all work without
/// command-specific code.
abstract class CliCommand {
  /// Creates a command.
  const CliCommand();

  /// Stable command name as typed by the user (e.g. `doctor`).
  String get name;

  /// One-line summary shown in `logixa --help`.
  String get description;

  /// Usage line shown by `logixa <command> --help`.
  String get usage => 'logixa $name [options]';

  /// Whether the command writes to disk by default.
  ChangeMode get mode => ChangeMode.preview;

  /// Whether the command accepts arbitrary positional arguments.
  bool get allowPositional => true;

  /// Executes the command and returns its result.
  Future<CommandResult> run(CliContext context, List<String> arguments);
}

/// Parsed global options shared by every command.
class GlobalOptions {
  /// Creates parsed global options.
  const GlobalOptions({
    this.version = false,
    this.help = false,
    this.json = false,
    this.verbose = false,
    this.noColor = false,
    this.offline = false,
  });

  /// `--version` was requested.
  final bool version;

  /// `--help` / `-h` was requested.
  final bool help;

  /// `--json` was requested (machine-readable output).
  final bool json;

  /// `--verbose` / `-v` was requested.
  final bool verbose;

  /// `--no-color` was requested.
  final bool noColor;

  /// `--offline` was requested.
  final bool offline;

  /// Parses global flags out of [arguments], returning the remainder.
  ///
  /// Unknown flags are left in the remainder so the selected command can
  /// own its own option set without the engine guessing.
  static ({GlobalOptions options, List<String> remaining}) parse(
    List<String> arguments,
  ) {
    var version = false;
    var help = false;
    var json = false;
    var verbose = false;
    var noColor = false;
    var offline = false;
    final remaining = <String>[];

    for (final argument in arguments) {
      switch (argument) {
        case '--version':
          version = true;
        case '-h':
        case '--help':
          help = true;
        case '--json':
          json = true;
        case '--verbose':
        case '-v':
          verbose = true;
        case '--no-color':
          noColor = true;
        case '--offline':
          offline = true;
        default:
          remaining.add(argument);
      }
    }

    return (
      options: GlobalOptions(
        version: version,
        help: help,
        json: json,
        verbose: verbose,
        noColor: noColor,
        offline: offline,
      ),
      remaining: remaining,
    );
  }
}

/// Provides the current working directory; injectable for tests.
abstract interface class WorkingDirectoryProvider {
  /// Returns the current directory used as the default project root.
  Directory get current;
}

/// Default provider backed by `Directory.current`.
class ProcessWorkingDirectory implements WorkingDirectoryProvider {
  /// Creates the provider.
  const ProcessWorkingDirectory();

  @override
  Directory get current => Directory.current;
}
