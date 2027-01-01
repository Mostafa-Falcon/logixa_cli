import 'dart:io';

import 'package:logixa_cli/src/commands/init.dart';
import 'package:logixa_cli/src/core/change_mode.dart';
import 'package:logixa_cli/src/core/command.dart';
import 'package:logixa_cli/src/core/context.dart';
import 'package:logixa_cli/src/core/errors.dart';
import 'package:logixa_cli/src/core/exit_codes.dart';
import 'package:logixa_cli/src/templates/generate_templates.dart';

/// Generates project artifacts from templates.
///
/// `logixa generate <kind> <name>` emits one artifact:
///
/// * `model` — an immutable model with `fromJson`, `toJson`, `copyWith` and
///   value equality (`lib/models/<name>.dart`).
/// * `route` — a typed `LxRoute` declaration (`lib/routes/<name>_route.dart`,
///   Flutter projects; requires `logixa_router`).
/// * `i18n` — a locale translation map (`lib/i18n/<locale>.dart`, Flutter
///   projects).
///
/// Unlike `add`, `generate` may complete the project for the artifact: when a
/// required Logixa package is missing it is added to `pubspec.yaml` (unless
/// `--no-pubspec` is passed). Existing files are never overwritten.
class GenerateCommand extends CliCommand {
  /// Creates the generate command.
  const GenerateCommand();

  @override
  String get name => 'generate';

  @override
  String get description =>
      'Generate a model, a typed route or a locale translation map.';

  @override
  String get usage => 'logixa generate <model|route|i18n> <name>';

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
    final pubspecFile = File('$root${Platform.pathSeparator}pubspec.yaml');
    if (!pubspecFile.existsSync()) {
      throw ProjectError(
        'No pubspec.yaml found in "$root". Run "logixa generate" inside a '
        'project.',
      );
    }
    final projectName = _projectName(root);
    final isFlutter = context.environment.isFlutterProject;
    if (!isFlutter &&
        (kind == GenerateKind.route || kind == GenerateKind.i18n)) {
      throw ProjectError(
        '${kind.name} generation is available in Flutter projects only. '
        'Use "logixa generate model" in a Dart package.',
      );
    }

    final GeneratePlan plan;
    try {
      plan = buildGeneratePlan(
        GenerateRequest(
          kind: kind,
          name: name,
          projectName: projectName,
          isFlutter: isFlutter,
        ),
      );
    } on InvalidGenerateName catch (error) {
      throw UsageError('${error.problems.join(' ')} Usage: $usage');
    } on GenerateNotSupported catch (error) {
      throw ProjectError(error.message);
    }
    log
      ..debug(
        'generate.plan',
        context: <String, Object?>{
          'kind': kind.name,
          'name': name,
          'files': plan.paths,
        },
      )
      ..info(
        'generate.start',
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
        dryRun: true,
        addedDependencies: const <String>[],
        pubspecChanged: false,
      );
      log.info(
        'generate.dry_run',
        context: <String, Object?>{'files': plan.paths},
      );
      return const CommandResult.ok();
    }

    final conflicts = <String>[
      for (final file in plan.files)
        if (File(file.platformPath(root)).existsSync()) file.path,
    ];
    if (conflicts.isNotEmpty) {
      log.warn(
        'generate.conflict',
        context: <String, Object?>{'files': conflicts},
      );
      throw ProjectError(
        'Refusing to overwrite existing file(s): ${conflicts.join(', ')}. '
        'Choose another name or delete the file first.',
      );
    }

    // Complete the project: a generated route needs logixa_router, while a
    // model and a translation map rely on packages every Logixa starter
    // already declares.
    var addedDependencies = const <String>[];
    var pubspecChanged = false;
    if (!options.noPubspec) {
      final packages = switch (kind) {
        GenerateKind.route => const <String>['logixa_router'],
        GenerateKind.model || GenerateKind.i18n => const <String>[],
      };
      final update = updatePubspecDependencies(
        pubspecFile.readAsStringSync(),
        isFlutter: isFlutter,
        packages: packages,
      );
      if (update.changed) {
        pubspecFile.writeAsStringSync(update.content);
        addedDependencies = update.added;
        pubspecChanged = true;
      }
    }

    final result = _writePlan(plan, root);
    _report(
      context,
      kind: kind,
      name: name,
      root: root,
      plan: plan,
      written: result.written,
      dryRun: false,
      addedDependencies: addedDependencies,
      pubspecChanged: pubspecChanged,
    );
    log.info(
      'generate.done',
      context: <String, Object?>{
        'written': result.written,
        'addedDependencies': addedDependencies,
      },
    );
    return CommandResult(
      exitCode: ExitCodes.success,
      changed: result.written.isNotEmpty || pubspecChanged,
    );
  }

  void _report(
    CliContext context, {
    required GenerateKind kind,
    required String name,
    required String root,
    required GeneratePlan plan,
    required List<String> written,
    required bool dryRun,
    required List<String> addedDependencies,
    required bool pubspecChanged,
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
      'files': plan.paths,
      'pubspec': <String, Object?>{
        'changed': pubspecChanged,
        'added': addedDependencies,
      },
    });
    if (context.settings.json) return;
    context.output
      ..line(
        dryRun
            ? 'Preview: generate ${kind.name} "$name"'
            : 'Generated ${kind.name} "$name"',
      )
      ..line('Root: $root')
      ..line();
    for (final path in plan.paths) {
      context.output.line('  ${written.contains(path) ? '+' : '~'} $path');
    }
    if (pubspecChanged) {
      context.output.line(
        '  + pubspec.yaml dependencies: ${addedDependencies.join(', ')}',
      );
    }
  }
}

final class _ParsedGenerate {
  const _ParsedGenerate({
    required this.kind,
    required this.name,
    required this.dryRun,
    required this.noPubspec,
  });

  final String kind;
  final String name;
  final bool dryRun;
  final bool noPubspec;
}

_ParsedGenerate _parseArguments(
  List<String> arguments, {
  required String usage,
}) {
  final positional = <String>[];
  var dryRun = false;
  var noPubspec = false;
  for (final argument in arguments) {
    if (argument == '--dry-run') {
      dryRun = true;
    } else if (argument == '--no-pubspec') {
      noPubspec = true;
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
  return _ParsedGenerate(
    kind: positional[0],
    name: positional[1],
    dryRun: dryRun,
    noPubspec: noPubspec,
  );
}

GenerateKind _parseKind(String value) => switch (value) {
  'model' || 'models' => GenerateKind.model,
  'route' || 'routes' => GenerateKind.route,
  'i18n' || 'translation' || 'translations' || 'locale' => GenerateKind.i18n,
  _ => throw UsageError(
    'Unknown generate target "$value". Expected model, route or i18n.',
  ),
};

/// Reads the package name from the project's `pubspec.yaml`.
String _projectName(String root) {
  final pubspec = File('$root${Platform.pathSeparator}pubspec.yaml');
  if (!pubspec.existsSync()) {
    throw ProjectError(
      'No pubspec.yaml found in "$root". Run "logixa generate" inside a '
      'project.',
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
  GeneratePlan plan,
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
Usage: logixa generate <model|route|i18n> <name> [options]

Targets:
  model    Immutable model with fromJson, toJson, copyWith and equality
  route    Typed LxRoute declaration (Flutter projects)
  i18n     Locale translation map for LxI18n (Flutter projects)

Options:
  --dry-run       Show the files without writing them
  --no-pubspec    Do not add missing dependencies to pubspec.yaml
  --json          Machine-readable output
  --help, -h      Show this help

Examples:
  logixa generate model order_item
  logixa generate route checkout
  logixa generate i18n ar
''';
