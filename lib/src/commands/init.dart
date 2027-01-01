import 'dart:io';

import 'package:logixa_cli/src/commands/create.dart';
import 'package:logixa_cli/src/core/change_mode.dart';
import 'package:logixa_cli/src/core/command.dart';
import 'package:logixa_cli/src/core/context.dart';
import 'package:logixa_cli/src/core/errors.dart';
import 'package:logixa_cli/src/core/exit_codes.dart';
import 'package:logixa_cli/src/scaffold/scaffold_options.dart';
import 'package:logixa_cli/src/scaffold/scaffold_plan.dart';
import 'package:logixa_cli/src/templates/project_templates.dart';
import 'package:yaml/yaml.dart';

/// Adds Logixa scaffolding to an existing project without overwriting files.
///
/// The project kind and name are read from the existing `pubspec.yaml`; the
/// selected features decide which Logixa packages are appended to its
/// dependencies. Files that already exist (README, `.gitignore`, ...) are
/// skipped and reported, never replaced.
class InitCommand extends CliCommand {
  /// Creates the command.
  const InitCommand();

  @override
  String get name => 'init';

  @override
  String get description =>
      'Add Logixa scaffolding and dependencies to an existing Dart or Flutter '
      'project without overwriting files.';

  @override
  String get usage => 'logixa init [options]';

  @override
  ChangeMode get mode => ChangeMode.apply;

  @override
  String get helpBody => scaffoldOptionHelp;

  @override
  Future<CommandResult> run(CliContext context, List<String> arguments) async {
    if (arguments.contains('-h') || arguments.contains('--help')) {
      _printHelp(context);
      return const CommandResult.ok();
    }
    final parsed = parseScaffoldArguments(arguments);
    if (parsed.positional.isNotEmpty) {
      throw UsageError(
        'Unexpected argument "${parsed.positional.first}". Usage: $usage',
        usage: usage,
      );
    }
    if (parsed.dryRun) {
      throw const UsageError('--dry-run is only supported by "create".');
    }

    final root = context.workingDirectory;
    final pubspec = File('$root${Platform.pathSeparator}pubspec.yaml');
    if (!pubspec.existsSync()) {
      throw ProjectError(
        'No pubspec.yaml found in "$root". Run "logixa init" inside an '
        'existing Dart or Flutter project, or "logixa create project <name>" '
        'to start a new one.',
      );
    }
    final yaml = _readPubspec(pubspec);
    final name = yaml['name'];
    if (name is! String || name.isEmpty) {
      throw ProjectError(
        'pubspec.yaml in "$root" has no "name". Fix it before running init.',
      );
    }
    final environment = yaml['environment'];
    final isFlutter =
        (environment is Map && environment['flutter'] != null) ||
        context.environment.isFlutterProject;

    var features = parsed.features;
    if (!isFlutter && features.designSystem) {
      context.output.warning(
        'logixa_design_system is a Flutter package; skipped for this Dart '
        'project.',
      );
      features = features.copyWith(designSystem: false);
    }
    // Build the full plan for the project, then keep only the files that are
    // missing: existing files are never touched by init.
    final options = ScaffoldOptions(
      name: name,
      kind: isFlutter ? ScaffoldKind.flutterApp : ScaffoldKind.dartPackage,
      description: parsed.description.isEmpty
          ? _existingDescription(yaml)
          : parsed.description,
      organization: parsed.organization,
      features: features,
      withTests: parsed.withTests,
      withAnalysisOptions: parsed.withAnalysisOptions,
    );
    final plan = buildCreatePlan(options);
    final missing = <ScaffoldFile>[
      for (final file in plan.files)
        if (file.path != 'pubspec.yaml' &&
            !File(file.platformPath(root)).existsSync())
          file,
    ];
    final existing = <String>[
      for (final file in plan.files)
        if (file.path != 'pubspec.yaml' &&
            File(file.platformPath(root)).existsSync())
          file.path,
    ];

    final pubspecUpdate = updatePubspecDependencies(
      pubspec.readAsStringSync(),
      isFlutter: isFlutter,
      packages: scaffoldDependencies(options),
    );
    final result = const ScaffoldWriter().apply(
      ScaffoldPlan(files: missing, summary: 'init "${options.name}"'),
      root,
    );
    if (pubspecUpdate.changed) {
      pubspec.writeAsStringSync(pubspecUpdate.content);
    }

    context.output.json({
      'schemaVersion': 1,
      'command': name,
      'ok': true,
      'root': root,
      'name': options.name,
      'kind': options.kind.name,
      'features': features.toJson(),
      'packages': scaffoldDependencies(options),
      'written': result.written,
      'skipped': existing,
      'pubspec': {
        'changed': pubspecUpdate.changed,
        'added': pubspecUpdate.added,
      },
    });
    if (!context.settings.json) {
      context.output
        ..line('Initialized "${options.name}" in $root')
        ..line();
      for (final path in result.written) {
        context.output.line('  + $path');
      }
      for (final path in existing) {
        context.output.line('  = $path (kept)');
      }
      if (pubspecUpdate.changed) {
        context.output.line(
          '  + pubspec.yaml dependencies: ${pubspecUpdate.added.join(', ')}',
        );
      }
      if (pubspecUpdate.added.isNotEmpty) {
        context.output
          ..line()
          ..line('Next: ${isFlutter ? 'flutter' : 'dart'} pub get');
      }
    }
    return CommandResult(
      exitCode: ExitCodes.success,
      changed: result.changed || pubspecUpdate.changed,
    );
  }

  void _printHelp(CliContext context) {
    context.output
      ..line('Usage: $usage')
      ..line()
      ..line(description)
      ..line()
      ..line(scaffoldOptionHelp);
  }
}

Map<Object?, Object?> _readPubspec(File pubspec) {
  try {
    final document = loadYaml(pubspec.readAsStringSync());
    if (document is! Map) {
      throw const ProjectError('pubspec.yaml is not a YAML mapping.');
    }
    return document;
  } on YamlException catch (error) {
    throw ProjectError('pubspec.yaml is not valid YAML: ${error.message}');
  }
}

String _existingDescription(Map<Object?, Object?> yaml) {
  final value = yaml['description'];
  return value is String ? value : '';
}

/// Result of merging Logixa dependencies into an existing `pubspec.yaml`.
class PubspecUpdate {
  /// Creates a pubspec update result.
  const PubspecUpdate({
    required this.content,
    required this.added,
    required this.changed,
  });

  /// Updated pubspec text (identical to the input when [changed] is false).
  final String content;

  /// Package names that were added to `dependencies`.
  final List<String> added;

  /// Whether the text differs from the input.
  final bool changed;
}

/// Package names that a project's `pubspec.yaml` already declares.
///
/// Reads the `dependencies:` block with the YAML parser, so it handles quoted
/// keys and every indentation style. Returns an empty set when the file has
/// no `dependencies:` block or is not valid YAML.
Set<String> declaredDependencyNames(String pubspecText) {
  try {
    final document = loadYaml(pubspecText);
    if (document is! Map) return <String>{};
    final dependencies = document['dependencies'];
    if (dependencies is! Map) return <String>{};
    return <String>{
      for (final key in dependencies.keys)
        if (key is String) key,
    };
  } on YamlException {
    return <String>{};
  }
}

/// Adds any of [packages] that are not yet declared under `dependencies`.
///
/// This is a deliberate line-based merge rather than a YAML re-serializer: it
/// preserves comments, ordering, and formatting of the user's pubspec. When
/// there is no top-level `dependencies:` block, one is inserted after
/// `environment:` (or before `dev_dependencies:` / at the end).
///
/// Existing dependencies are detected with [declaredDependencyNames] so
/// quoted keys such as `"logixa_state": any` are not added twice. [version]
/// overrides the default `any` constraint for the added packages.
PubspecUpdate updatePubspecDependencies(
  String content, {
  required bool isFlutter,
  required List<String> packages,
  String? version,
}) {
  final eol = content.contains('\r\n') ? '\r\n' : '\n';
  final normalized = content.replaceAll('\r\n', '\n').split('\n');

  int? dependenciesIndex;
  int? dependenciesEnd;
  for (var i = 0; i < normalized.length; i++) {
    final line = normalized[i];
    if (line == 'dependencies:' || line.startsWith('dependencies:')) {
      dependenciesIndex = i;
      // The block ends at the first non-blank line without indentation.
      dependenciesEnd = normalized.length;
      for (var j = i + 1; j < normalized.length; j++) {
        final candidate = normalized[j];
        if (candidate.trim().isEmpty) continue;
        if (!candidate.startsWith(' ') && !candidate.startsWith('\t')) {
          dependenciesEnd = j;
          break;
        }
      }
      break;
    }
  }

  final added = <String>[];
  final block = <String>[];
  final existingNames = declaredDependencyNames(content);
  final constraint = version == null || version.isEmpty ? 'any' : version;
  for (final package in packages) {
    if (existingNames.contains(package)) continue;
    added.add(package);
    block.add('  $package: $constraint');
  }
  if (added.isEmpty) {
    return PubspecUpdate(content: content, added: const [], changed: false);
  }

  final next = List<String>.of(normalized);
  if (dependenciesIndex != null) {
    // Insert right after the last non-blank line of the block.
    var insertAt = dependenciesEnd!;
    while (insertAt > dependenciesIndex + 1 &&
        next[insertAt - 1].trim().isEmpty) {
      insertAt--;
    }
    next.insertAll(insertAt, block);
  } else {
    final header = <String>['dependencies:', ...block];
    final environmentIndex = next.indexWhere(
      (line) => line == 'environment:' || line.startsWith('environment:'),
    );
    int insertAt;
    if (environmentIndex >= 0) {
      insertAt = environmentIndex + 1;
      while (insertAt < next.length &&
          (next[insertAt].startsWith(' ') || next[insertAt].trim().isEmpty)) {
        insertAt++;
      }
      header.insert(0, '');
    } else {
      final devIndex = next.indexWhere(
        (line) =>
            line == 'dev_dependencies:' || line.startsWith('dev_dependencies:'),
      );
      insertAt = devIndex >= 0 ? devIndex : next.length;
      if (devIndex >= 0) header.insert(0, '');
    }
    next.insertAll(insertAt, header);
    if (insertAt + header.length < next.length &&
        next[insertAt + header.length].trim().isNotEmpty) {
      next.insert(insertAt + header.length, '');
    }
  }
  final updated = next.join(eol);
  // Preserve a trailing newline when the original had one.
  final result = content.endsWith('\n') && !updated.endsWith('\n')
      ? '$updated$eol'
      : updated;
  return PubspecUpdate(content: result, added: added, changed: true);
}
