import 'dart:io';

import 'package:logixa_cli/src/core/change_mode.dart';
import 'package:logixa_cli/src/core/command.dart';
import 'package:logixa_cli/src/core/context.dart';
import 'package:logixa_cli/src/core/errors.dart';
import 'package:logixa_cli/src/core/exit_codes.dart';
import 'package:logixa_cli/src/scaffold/scaffold_options.dart';
import 'package:logixa_cli/src/scaffold/scaffold_plan.dart';
import 'package:logixa_cli/src/templates/project_templates.dart';

/// Creates a new Logixa project from a template plan.
///
/// `logixa create project <name>` writes the plan by default. Pass
/// `--dry-run` to preview the file list without touching disk.
class CreateCommand extends CliCommand {
  /// Creates the command.
  const CreateCommand();

  @override
  String get name => 'create';

  @override
  String get description =>
      'Create a new Flutter app or Dart package wired with Logixa libraries.';

  @override
  String get usage => 'logixa create project <name> [options]';

  @override
  ChangeMode get mode => ChangeMode.apply;

  @override
  String get helpBody => scaffoldOptionHelp;

  @override
  Future<CommandResult> run(CliContext context, List<String> arguments) async {
    // Global parsing strips `--help` before the command runs, so check the
    // raw arguments as well for embedded callers that bypass `LogixaCli.run`.
    if (arguments.contains('-h') || arguments.contains('--help')) {
      _printHelp(context);
      return const CommandResult.ok();
    }
    final parsed = parseScaffoldArguments(arguments);
    if (parsed.positional.isEmpty) {
      throw UsageError('Missing project name. Usage: $usage', usage: usage);
    }
    final subject = parsed.positional.first;
    if (subject != 'project') {
      throw UsageError(
        'Unknown create target "$subject". Did you mean '
        '"logixa create project <name>"?',
        usage: usage,
      );
    }
    if (parsed.positional.length < 2) {
      throw UsageError('Missing project name. Usage: $usage', usage: usage);
    }
    if (parsed.positional.length > 2) {
      throw UsageError(
        'Unexpected argument "${parsed.positional[2]}". Usage: $usage',
        usage: usage,
      );
    }

    final projectName = parsed.positional[1];
    final problems = ScaffoldOptions.validateName(projectName);
    if (problems.isNotEmpty) {
      throw UsageError(problems.join(' '), usage: usage);
    }
    final options = parsed.toOptions(name: projectName);

    // `--dry-run` wins over the default apply mode; the two conflict.
    if (parsed.dryRun && parsed.apply) {
      throw UsageError(
        '--dry-run and --apply cannot be combined.',
        usage: usage,
      );
    }
    final dryRun = parsed.dryRun;

    final root = resolveProjectRoot(context.workingDirectory, projectName);
    final target = Directory(root);
    if (directoryHasContent(target)) {
      throw ProjectError(
        'Target directory "$root" already exists and is not empty. '
        'Use "logixa init" inside an existing project, or choose a new name.',
      );
    }

    final plan = buildCreatePlan(options);
    if (dryRun) {
      context.output.json({
        'schemaVersion': 1,
        'command': name,
        'target': 'project',
        'ok': true,
        'dryRun': true,
        'root': root,
        'name': options.name,
        'kind': options.kind.name,
        'features': options.features.toJson(),
        'packages': scaffoldDependencies(options),
        'plan': plan.toJson(),
      });
      if (!context.settings.json) {
        context.output
          ..line('Preview: ${plan.summary}')
          ..line('Target: $root')
          ..line()
          ..line('Would create:');
        for (final path in plan.paths) {
          context.output.line('  $path');
        }
        for (final note in plan.notes) {
          context.output.line('  $note');
        }
      }
      return const CommandResult.ok();
    }

    final result = const ScaffoldWriter().apply(plan, root);
    context.output.json({
      'schemaVersion': 1,
      'command': name,
      'target': 'project',
      'ok': true,
      'dryRun': false,
      'root': result.root,
      'name': options.name,
      'kind': options.kind.name,
      'features': options.features.toJson(),
      'packages': scaffoldDependencies(options),
      'written': result.written,
      'skipped': result.skipped,
      'plan': plan.toJson(),
    });
    if (!context.settings.json) {
      context.output
        ..line('Created ${plan.summary}')
        ..line('Root: ${result.root}')
        ..line();
      for (final path in result.written) {
        context.output.line('  + $path');
      }
      for (final note in plan.notes) {
        context.output.line();
        context.output.line(note);
      }
    }
    return CommandResult(exitCode: ExitCodes.success, changed: result.changed);
  }

  void _printHelp(CliContext context) {
    context.output
      ..line('Usage: logixa create project <name> [options]')
      ..line()
      ..line(description)
      ..line()
      ..line(scaffoldOptionHelp);
  }
}

/// Options shared by `logixa create project` and `logixa init`.
const String scaffoldOptionHelp = '''
Options:
  --kind flutter|dart   Project kind (default: flutter)
  --description <text>  One-line description for pubspec.yaml
  --org <reverse.dns>   Organization for bundle ids (default: com.example)
  --state / --no-state  Include logixa_state (default: on)
  --design-system       Include logixa_design_system (Flutter only)
  --router              Include logixa_router
  --logger              Include logixa_logger
  --math                Include logixa_math
  --db-sync             Include logixa_db_sync (needs a backend at runtime)
  --features a,b,c      Comma list of feature flags (overrides defaults)
  --no-tests            Skip the starter test
  --no-analysis         Skip analysis_options.yaml
  --dry-run             Show the files without writing them (create only)
  --apply               Explicitly write files (create default)
  --help, -h            Show this help

Examples:
  logixa create project todo_app --router --logger
  logixa create project calc --kind dart --math --dry-run
''';

/// Result of parsing scaffold-specific flags out of an argument list.
class ParsedScaffoldArguments {
  /// Creates parsed arguments.
  const ParsedScaffoldArguments({
    required this.positional,
    required this.kind,
    required this.description,
    required this.organization,
    required this.features,
    required this.withTests,
    required this.withAnalysisOptions,
    required this.dryRun,
    required this.apply,
    required this.wantsHelp,
  });

  /// Positional arguments (not starting with `-`).
  final List<String> positional;

  /// Selected project kind.
  final ScaffoldKind kind;

  /// One-line description.
  final String description;

  /// Reverse-DNS organization.
  final String organization;

  /// Selected Logixa features.
  final ScaffoldFeatures features;

  /// Whether a starter test is generated.
  final bool withTests;

  /// Whether `analysis_options.yaml` is generated.
  final bool withAnalysisOptions;

  /// Whether `--dry-run` was passed.
  final bool dryRun;

  /// Whether `--apply` was passed.
  final bool apply;

  /// Whether `--help` / `-h` was passed.
  final bool wantsHelp;

  /// Converts the parsed flags into [ScaffoldOptions] for [name].
  ScaffoldOptions toOptions({required String name}) => ScaffoldOptions(
    name: name,
    kind: kind,
    description: description,
    organization: organization,
    features: features,
    withTests: withTests,
    withAnalysisOptions: withAnalysisOptions,
  );
}

/// Parses scaffold flags shared by `create` and `init`.
///
/// Throws [UsageError] for unknown flags, missing values, or invalid values.
ParsedScaffoldArguments parseScaffoldArguments(List<String> arguments) {
  final positional = <String>[];
  var kind = ScaffoldKind.flutterApp;
  var description = '';
  var organization = 'com.example';
  var features = const ScaffoldFeatures();
  var withTests = true;
  var withAnalysisOptions = true;
  var dryRun = false;
  var apply = false;
  var wantsHelp = false;

  String valueFor(int index, String flag) {
    if (index + 1 >= arguments.length || arguments[index + 1].startsWith('-')) {
      throw UsageError('Missing value for $flag.');
    }
    return arguments[index + 1];
  }

  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    switch (argument) {
      case '-h':
      case '--help':
        wantsHelp = true;
      case '--dry-run':
        dryRun = true;
      case '--apply':
        apply = true;
      case '--description':
        description = valueFor(i, argument);
        i++;
      case '--org':
        organization = valueFor(i, argument);
        i++;
      case '--kind':
        kind = _parseKind(valueFor(i, argument));
        i++;
      case '--features':
        features = _parseFeatures(valueFor(i, argument), base: features);
        i++;
      case '--state':
        features = features.copyWith(state: true);
      case '--no-state':
        features = features.copyWith(state: false);
      case '--design-system':
        features = features.copyWith(designSystem: true);
      case '--no-design-system':
        features = features.copyWith(designSystem: false);
      case '--router':
        features = features.copyWith(router: true);
      case '--no-router':
        features = features.copyWith(router: false);
      case '--logger':
        features = features.copyWith(logger: true);
      case '--no-logger':
        features = features.copyWith(logger: false);
      case '--math':
        features = features.copyWith(math: true);
      case '--no-math':
        features = features.copyWith(math: false);
      case '--db-sync':
        features = features.copyWith(dbSync: true);
      case '--no-db-sync':
        features = features.copyWith(dbSync: false);
      case '--tests':
        withTests = true;
      case '--no-tests':
        withTests = false;
      case '--analysis':
        withAnalysisOptions = true;
      case '--no-analysis':
        withAnalysisOptions = false;
      default:
        if (argument.startsWith('-')) {
          throw UsageError('Unknown option "$argument".');
        }
        positional.add(argument);
    }
  }

  return ParsedScaffoldArguments(
    positional: positional,
    kind: kind,
    description: description,
    organization: organization,
    features: features,
    withTests: withTests,
    withAnalysisOptions: withAnalysisOptions,
    dryRun: dryRun,
    apply: apply,
    wantsHelp: wantsHelp,
  );
}

ScaffoldKind _parseKind(String value) => switch (value) {
  'flutter' || 'flutter_app' || 'app' => ScaffoldKind.flutterApp,
  'dart' || 'dart_package' || 'package' || 'cli' => ScaffoldKind.dartPackage,
  _ => throw UsageError(
    'Invalid --kind "$value". Expected "flutter" or "dart".',
  ),
};

ScaffoldFeatures _parseFeatures(
  String value, {
  required ScaffoldFeatures base,
}) {
  final names = value
      .split(',')
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty)
      .toList();
  if (names.isEmpty) {
    throw const UsageError('--features requires at least one feature name.');
  }
  if (names.contains('none') && names.length > 1) {
    throw const UsageError('"none" cannot be combined with other features.');
  }
  var next = base.copyWith(
    designSystem: false,
    router: false,
    logger: false,
    math: false,
    dbSync: false,
  );
  for (final name in names) {
    next = switch (name) {
      'state' => next.copyWith(state: true),
      'design-system' ||
      'designSystem' ||
      'design_system' => next.copyWith(designSystem: true),
      'router' => next.copyWith(router: true),
      'logger' => next.copyWith(logger: true),
      'math' => next.copyWith(math: true),
      'db-sync' || 'dbSync' || 'db_sync' => next.copyWith(dbSync: true),
      'none' => next.copyWith(state: false),
      _ => throw UsageError(
        'Unknown feature "$name". Valid: state, design-system, router, '
        'logger, math, db-sync, none.',
      ),
    };
  }
  return next;
}
