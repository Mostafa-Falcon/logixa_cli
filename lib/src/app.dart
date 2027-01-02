import 'dart:io';

import 'package:logixa_cli/src/commands/add.dart';
import 'package:logixa_cli/src/commands/check_graph.dart';
import 'package:logixa_cli/src/commands/create.dart';
import 'package:logixa_cli/src/commands/doctor.dart';
import 'package:logixa_cli/src/commands/generate.dart';
import 'package:logixa_cli/src/commands/init.dart';
import 'package:logixa_cli/src/commands/inventory.dart';
import 'package:logixa_cli/src/commands/lx_tools.dart';
import 'package:logixa_cli/src/commands/upgrade.dart';
import 'package:logixa_cli/src/core/cancellation.dart';
import 'package:logixa_cli/src/core/cli_log.dart';
import 'package:logixa_cli/src/core/command.dart';
import 'package:logixa_cli/src/core/context.dart';
import 'package:logixa_cli/src/core/errors.dart';
import 'package:logixa_cli/src/core/exit_codes.dart';
import 'package:logixa_cli/src/core/output.dart';
import 'package:logixa_cli/src/environment/environment.dart';
import 'package:logixa_cli/src/registry/registry.dart';
import 'package:logixa_cli/src/registry/registry_validator.dart';

/// The Logixa CLI application: owns the command table and the run loop.
///
/// One instance can be reused; every [run] call is independent and safe for
/// in-process tests.
class LogixaCli {
  /// Creates the CLI with its default command set.
  LogixaCli({
    List<CliCommand>? commands,
    this.environmentProbe,
    this.outputFactory,
    this.workingDirectoryOverride,
  }) : _commands = commands ?? _defaultCommands();

  final List<CliCommand> _commands;

  /// Host probe; tests inject a fake to avoid spawning real tools.
  final EnvironmentProbe? environmentProbe;

  /// Output factory; tests inject a [BufferOutputSink].
  final OutputSink Function(CliSettings settings)? outputFactory;

  /// Directory inspected instead of `Directory.current`.
  final String? workingDirectoryOverride;

  /// CLI version reported by `logixa --version`.
  static const String version = '0.6.0';

  static List<CliCommand> _defaultCommands() => [
    const ListCommand(),
    const InfoCommand(),
    const DoctorCommand(),
    const CheckCommand(),
    const GraphCommand(),
    const CreateCommand(),
    const InitCommand(),
    const AddCommand(),
    const GenerateCommand(),
    const UpgradeCommand(),
    const LxToolsCommand(),
  ];

  /// A read-only view of the command table.
  List<CliCommand> get commands => List.unmodifiable(_commands);

  /// Runs the CLI for one invocation and returns the process exit code.
  ///
  /// This method never throws for expected failures: it maps [CliError]s to
  /// exit codes and prints the message to the output sink.
  Future<int> run(List<String> arguments) async {
    // Probe `--json` up front so even an option-parsing failure is reported
    // in the requested output format.
    final wantsJson = arguments.contains('--json');
    final settings = CliSettings(
      json: wantsJson,
      verbose: arguments.any((a) => a == '--verbose' || a == '-v'),
      color: !arguments.contains('--no-color'),
      offline: arguments.contains('--offline'),
    );
    final output =
        outputFactory?.call(settings) ??
        ConsoleOutputSink(
          stdout: stdout,
          stderr: stderr,
          jsonMode: settings.json,
          verbose: settings.verbose,
        );
    final GlobalOptions options;
    final List<String> remaining;
    try {
      final parsed = GlobalOptions.parse(arguments);
      options = parsed.options;
      remaining = parsed.remaining;
    } on UsageError catch (error) {
      _reportError(
        output,
        settings.json,
        error.code,
        error.message,
        exitCode: ExitCodes.usage,
      );
      return ExitCodes.usage;
    }

    try {
      // Global flags win before any command lookup.
      if (options.version) {
        if (settings.json) {
          output.json({'schemaVersion': 1, 'version': version});
        } else {
          output.line('logixa $version');
        }
        return ExitCodes.success;
      }

      final commandName = remaining.isEmpty ? null : remaining.first;
      final commandArguments = remaining.isEmpty
          ? const <String>[]
          : remaining.sublist(1);

      // Top-level help.
      if (options.help && commandName == null) {
        _printHelp(output, null);
        return ExitCodes.success;
      }
      if (commandName == null) {
        _printHelp(output, null);
        return ExitCodes.usage;
      }

      final command = _findCommand(commandName);
      if (command == null) {
        // Allow `logixa <command> --help` for an unknown command to give
        // the best possible hint instead of a stack trace.
        if (options.help) {
          _printHelp(output, null);
          return ExitCodes.usage;
        }
        final message =
            'Unknown command "$commandName". Run "logixa --help" for usage.';
        if (settings.json) {
          output.json({
            'schemaVersion': 1,
            'command': commandName,
            'exitCode': ExitCodes.usage,
            'ok': false,
            'error': {'code': 'usage', 'message': message},
          });
        } else {
          output.error(message);
        }
        return ExitCodes.usage;
      }

      if (options.help) {
        _printHelp(output, command);
        return ExitCodes.success;
      }

      final context = await _buildContext(
        settings: settings,
        output: output,
        command: command,
        arguments: commandArguments,
        registryPath: options.registryPath,
      );
      context.log.logger.info(
        'command.start',
        context: <String, Object?>{
          'command': command.name,
          'arguments': commandArguments,
        },
      );
      try {
        final result = await command.run(context, commandArguments);
        context.log.logger.info(
          'command.done',
          context: <String, Object?>{
            'command': command.name,
            'exitCode': result.exitCode,
            'changed': result.changed,
          },
        );
        return result.exitCode;
      } finally {
        await context.log.close();
        if (settings.verbose) {
          for (final record in context.log.records) {
            mirrorRecordToOutput(record, output);
          }
        }
      }
    } on CliError catch (error) {
      final exitCode = switch (error.code) {
        'usage' => ExitCodes.usage,
        'unavailable' => ExitCodes.unavailable,
        'project' => ExitCodes.project,
        _ => ExitCodes.failure,
      };
      _reportError(
        output,
        settings.json,
        error.code,
        error.message,
        exitCode: exitCode,
      );
      return exitCode;
    } on FileSystemException catch (error) {
      _reportError(
        output,
        settings.json,
        'filesystem',
        error.message,
        exitCode: ExitCodes.failure,
      );
      return ExitCodes.failure;
    }
  }

  CliCommand? _findCommand(String name) {
    for (final command in _commands) {
      if (command.name == name) return command;
    }
    return null;
  }

  Future<CliContext> _buildContext({
    required CliSettings settings,
    required OutputSink output,
    required CliCommand command,
    required List<String> arguments,
    String? registryPath,
  }) async {
    final override = workingDirectoryOverride;
    final probe =
        environmentProbe ??
        EnvironmentProbe(
          workingDirectoryOverride: override == null
              ? null
              : Directory(override),
        );
    final environment = await probe.probe();
    return CliContext(
      workingDirectory: environment.workingDirectory,
      output: output,
      settings: settings,
      environment: environment,
      registry: _loadRegistry(registryPath),
      cancellation: CancellationToken(),
      mode: command.mode,
      verbose: settings.verbose,
      log: CliLog(),
    );
  }

  /// Loads the registry for this invocation: the embedded snapshot, or the
  /// file named by `--registry <path>`.
  ///
  /// A missing or invalid file is reported as a usage error naming the
  /// offending JSON path, so a broken local registry fails fast instead of
  /// producing wrong compatibility verdicts.
  LogixaRegistry _loadRegistry(String? path) {
    if (path == null) return LogixaRegistry.embedded();
    final file = File(path);
    if (!file.existsSync()) {
      throw UsageError('Registry file not found: $path');
    }
    try {
      return LogixaRegistry.fromFile(file);
    } on RegistryFormatException catch (error) {
      throw UsageError('Invalid registry file "$path": ${error.message}');
    }
  }

  void _printHelp(OutputSink output, CliCommand? command) {
    if (command != null) {
      output
        ..line('Usage: ${command.usage}')
        ..line()
        ..line(command.description);
      final helpBody = command.helpBody;
      if (helpBody.isNotEmpty) {
        output
          ..line()
          ..line(helpBody);
      }
      output
        ..line()
        ..line('Global options:')
        ..line('  --json        Machine-readable JSON output')
        ..line('  --verbose, -v Verbose diagnostics on stderr')
        ..line('  --no-color    Disable ANSI colors')
        ..line('  --offline     Do not access the network')
        ..line('  --registry    Use a local registry JSON file instead of the')
        ..line('                embedded snapshot (e.g. --registry path)')
        ..line('  --version     Print the CLI version')
        ..line('  --help, -h    Show this help')
        ..line()
        ..line('Works with any Dart or Flutter project — Logixa packages are')
        ..line('optional additions, never required.');
      return;
    }

    final width = _commands.fold<int>(
      12,
      (max, command) => command.name.length > max ? command.name.length : max,
    );
    output
      ..line('LOGIXA Developer CLI')
      ..line('Unified developer experience for the Logixa package ecosystem.')
      ..line()
      ..line('Usage: logixa <command> [options]')
      ..line()
      ..line('Commands:');
    for (final command in _commands) {
      output.line('  ${command.name.padRight(width)}  ${command.description}');
    }
    output
      ..line()
      ..line('Global options:')
      ..line('  --json        Machine-readable JSON output')
      ..line('  --verbose, -v Verbose diagnostics on stderr')
      ..line('  --no-color    Disable ANSI colors')
      ..line('  --offline     Do not access the network')
      ..line('  --registry    Use a local registry JSON file instead of the')
      ..line('                embedded snapshot (e.g. --registry path)')
      ..line('  --version     Print the CLI version')
      ..line('  --help, -h    Show this help')
      ..line()
      ..line('Works in any Dart or Flutter project. Logixa libraries are')
      ..line('optional additions, never a requirement.');
  }

  void _reportError(
    OutputSink output,
    bool json,
    String code,
    String message, {
    int? exitCode,
  }) {
    if (json) {
      output.json({
        'schemaVersion': 1,
        'exitCode': exitCode ?? ExitCodes.failure,
        'ok': false,
        'error': {'code': code, 'message': message},
      });
    } else {
      output.error(message);
    }
  }
}
