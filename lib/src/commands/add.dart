import 'dart:io';

import 'package:logixa_cli/src/core/change_mode.dart';
import 'package:logixa_cli/src/core/command.dart';
import 'package:logixa_cli/src/core/context.dart';
import 'package:logixa_cli/src/core/errors.dart';
import 'package:logixa_cli/src/core/exit_codes.dart';
import 'package:logixa_cli/src/templates/feature_templates.dart';

/// Adds a new feature slice to an existing Logixa project.
///
/// `logixa add <kind> <name>` generates the file(s) for one unit of work:
///
/// * `store` — an `LxStore` with a signal, an action and a unit test.
/// * `screen` — a Flutter page with a scoped store (Flutter projects only).
/// * `service` — a plain Dart service class.
/// * `model` — an immutable data class with `==`, `hashCode` and `toString`.
///
/// Files are created relative to the current project; existing files are
/// never overwritten. `--dry-run` previews the plan and `--json` reports it.
class AddCommand extends CliCommand {
  /// Creates the add command.
  const AddCommand();

  @override
  String get name => 'add';

  @override
  String get description =>
      'Generate a new store, screen, service or model inside a Logixa '
      'project.';

  @override
  String get usage => 'logixa add <store|screen|service|model> <name>';

  @override
  ChangeMode get mode => ChangeMode.apply;

  @override
  String get helpBody => _help;

  @override
  Future<CommandResult> run(CliContext context, List<String> arguments) async {
    if (arguments.contains('-h') || arguments.contains('--help')) {
      context.output
        ..line('Usage: $usage')
        ..line()
        ..line(description)
        ..line()
        ..line(_help);
      return const CommandResult.ok();
    }

    final log = context.log;
    final options = _parseArguments(arguments, usage: usage);
    final kind = _parseKind(options.kind);
    final name = options.name;

    final root = context.workingDirectory;
    final projectName = _projectName(root);
    final isFlutter = context.environment.isFlutterProject;
    if (kind == FeatureKind.screen && !isFlutter) {
      throw const ProjectError(
        'Screens are Flutter widgets; this project is not a Flutter app. '
        'Use "logixa add store" or "logixa add service" instead.',
      );
    }

    final FeaturePlan plan;
    try {
      plan = buildFeaturePlan(
        FeatureRequest(
          kind: kind,
          name: name,
          projectName: projectName,
          isFlutter: isFlutter,
        ),
      );
    } on InvalidFeatureName catch (error) {
      throw UsageError('${error.problems.join(' ')} Usage: $usage');
    }
    log
      ..debug(
        'add.plan',
        context: <String, Object?>{
          'kind': kind.name,
          'name': name,
          'files': plan.paths,
        },
      )
      ..info(
        'add.start',
        context: <String, Object?>{
          'kind': kind.name,
          'name': name,
          'root': root,
          'dryRun': options.dryRun,
        },
      );

    if (options.dryRun) {
      _report(
        context,
        kind: kind,
        name: name,
        root: root,
        plan: plan,
        written: const <String>[],
        skipped: const <String>[],
        dryRun: true,
      );
      log.info('add.dry_run', context: <String, Object?>{'files': plan.paths});
      return const CommandResult.ok();
    }

    final conflicts = <String>[
      for (final file in plan.files)
        if (File(file.platformPath(root)).existsSync()) file.path,
    ];
    if (conflicts.isNotEmpty) {
      log.warn('add.conflict', context: <String, Object?>{'files': conflicts});
      throw ProjectError(
        'Refusing to overwrite existing file(s): ${conflicts.join(', ')}. '
        'Choose another name or delete the file first.',
      );
    }

    final result = _writePlan(plan, root);
    _report(
      context,
      kind: kind,
      name: name,
      root: root,
      plan: plan,
      written: result.written,
      skipped: result.skipped,
      dryRun: false,
    );
    log.info('add.done', context: <String, Object?>{'written': result.written});
    return CommandResult(
      exitCode: ExitCodes.success,
      changed: result.written.isNotEmpty,
    );
  }

  void _report(
    CliContext context, {
    required FeatureKind kind,
    required String name,
    required String root,
    required FeaturePlan plan,
    required List<String> written,
    required List<String> skipped,
    required bool dryRun,
  }) {
    context.output.json(<String, Object?>{
      'schemaVersion': 1,
      'command': this.name,
      'ok': true,
      'dryRun': dryRun,
      'kind': kind.name,
      'name': name,
      'root': root,
      'written': written,
      'skipped': skipped,
      'files': plan.paths,
    });
    if (context.settings.json) return;
    context.output
      ..line(
        dryRun
            ? 'Preview: add ${kind.name} "$name"'
            : 'Added ${kind.name} "$name"',
      )
      ..line('Root: $root')
      ..line();
    for (final path in plan.paths) {
      context.output.line('  ${written.contains(path) ? '+' : '~'} $path');
    }
  }
}

final class _ParsedAdd {
  const _ParsedAdd({
    required this.kind,
    required this.name,
    required this.dryRun,
  });

  final String kind;
  final String name;
  final bool dryRun;
}

_ParsedAdd _parseArguments(List<String> arguments, {required String usage}) {
  final positional = <String>[];
  var dryRun = false;
  for (final argument in arguments) {
    if (argument == '--dry-run') {
      dryRun = true;
    } else if (argument.startsWith('-')) {
      throw UsageError('Unknown option "$argument".', usage: usage);
    } else {
      positional.add(argument);
    }
  }
  if (positional.length < 2) {
    throw UsageError('Missing arguments. Usage: $usage', usage: usage);
  }
  if (positional.length > 2) {
    throw UsageError(
      'Unexpected argument "${positional[2]}". Usage: $usage',
      usage: usage,
    );
  }
  return _ParsedAdd(kind: positional[0], name: positional[1], dryRun: dryRun);
}

FeatureKind _parseKind(String value) => switch (value) {
  'store' || 'stores' => FeatureKind.store,
  'screen' || 'screens' || 'page' => FeatureKind.screen,
  'service' || 'services' => FeatureKind.service,
  'model' || 'models' => FeatureKind.model,
  _ => throw UsageError(
    'Unknown add target "$value". Expected store, screen, service or model.',
  ),
};

/// Reads the package name from the project's `pubspec.yaml`.
String _projectName(String root) {
  final pubspec = File('$root${Platform.pathSeparator}pubspec.yaml');
  if (!pubspec.existsSync()) {
    throw ProjectError(
      'No pubspec.yaml found in "$root". Run "logixa add" inside a project.',
    );
  }
  for (final line in pubspec.readAsLinesSync()) {
    if (line.startsWith('name:')) {
      final value = line.substring('name:'.length).trim();
      if (value.isNotEmpty) return value;
    }
  }
  throw ProjectError('pubspec.yaml in "$root" has no "name".');
}

({List<String> written, List<String> skipped}) _writePlan(
  FeaturePlan plan,
  String root,
) {
  final written = <String>[];
  final skipped = <String>[];
  for (final file in plan.files) {
    final target = File(file.platformPath(root));
    if (target.existsSync()) {
      skipped.add(file.path);
      continue;
    }
    target.parent.createSync(recursive: true);
    target.writeAsStringSync(file.content);
    written.add(file.path);
  }
  return (written: written, skipped: skipped);
}

const String _help = '''
Usage: logixa add <store|screen|service|model> <name> [options]

Targets:
  store    LxStore with a signal, an action and a unit test
  screen   Flutter page with a scoped store (Flutter projects only)
  service  Plain Dart service class
  model    Immutable data class with ==, hashCode and toString

Options:
  --dry-run     Show the files without writing them
  --json        Machine-readable output
  --help, -h    Show this help

Examples:
  logixa add store cart
  logixa add screen checkout
  logixa add service api_client
  logixa add model order_item
''';
