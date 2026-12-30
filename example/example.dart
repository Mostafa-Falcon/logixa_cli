/// Example: run the Logixa CLI in-process and inspect its result.
///
/// The command surface lives in `package:logixa_cli/logixa_cli.dart`, so the
/// CLI can be embedded by other tools and tested without spawning a process.
///
/// Run from the package root:
///
/// ```bash
/// dart run example/example.dart doctor
/// dart run example/example.dart list --json
/// dart run example/example.dart --version
/// ```
library;

import 'dart:io';

import 'package:logixa_cli/logixa_cli.dart';

Future<void> main(List<String> arguments) async {
  // A buffer sink captures stdout/stderr without touching the terminal.
  final sink = BufferOutputSink();
  final cli = LogixaCli(outputFactory: (_) => sink);

  // `--help` is a safe default for first-time users.
  final args = arguments.isEmpty ? <String>['--help'] : arguments;
  final exitCode = await cli.run(args);

  // Print what the CLI produced so the result is visible in this example.
  for (final line in sink.lines) {
    stdout.writeln(line);
  }
  for (final line in sink.errors) {
    stderr.writeln(line);
  }
  stdout.writeln('exit code: $exitCode');
}
