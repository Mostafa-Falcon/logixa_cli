import 'dart:io';

import 'package:logixa_cli/logixa_cli.dart';

/// CLI entry point for the Logixa Developer CLI.
///
/// All logic lives in `package:logixa_cli` so the command surface can be
/// tested in-process (no subprocess needed) and embedded by other tools.
Future<void> main(List<String> arguments) async {
  final exitCode = await LogixaCli().run(arguments);
  exit(exitCode);
}
