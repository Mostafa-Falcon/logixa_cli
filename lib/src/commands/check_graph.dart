import 'dart:io';

import 'package:logixa_cli/src/commands/doctor.dart';
import 'package:logixa_cli/src/core/command.dart';
import 'package:logixa_cli/src/core/context.dart';
import 'package:logixa_cli/src/core/exit_codes.dart';
import 'package:logixa_cli/src/environment/environment.dart';
import 'package:yaml/yaml.dart';

/// Validates that the Logixa packages declared in the current project resolve
/// cleanly against the host environment and project SDK constraints.
class CheckCommand extends CliCommand {
  /// Creates the `check` command.
  const CheckCommand();

  @override
  String get name => 'check';

  @override
  String get description =>
      'Verify declared Logixa dependencies against the project SDK and platform.';

  @override
  Future<CommandResult> run(CliContext context, List<String> arguments) async {
    final report = const DoctorCommand().diagnose(context);
    final env = context.environment;

    if (env.projectKind == ProjectKind.none) {
      const msg = 'No pubspec.yaml found in working directory.';
      if (context.settings.json) {
        context.output.json({
          'schemaVersion': 1,
          'command': name,
          'ok': false,
          'exitCode': ExitCodes.project,
          'error': msg,
          'declared': const <Object?>[],
          'issues': const <String>[msg],
        });
      } else {
        context.output.error(msg);
      }
      return const CommandResult(exitCode: ExitCodes.project);
    }

    final declared = env.projectDependencies;
    final declaredVerdicts = [
      for (final pkg in report.packages)
        if (declared.contains(pkg.descriptor.packageName)) pkg,
    ];

    final blockers = <String>[
      for (final v in declaredVerdicts)
        if (v.status == CompatibilityStatus.incompatible)
          '${v.descriptor.packageName}: ${v.reasons.join(' ')}',
    ];

    final warnings = <String>[
      for (final v in declaredVerdicts)
        if (v.status == CompatibilityStatus.needsSetup)
          '${v.descriptor.packageName}: ${v.reasons.join(' ')}',
    ];

    final ok = blockers.isEmpty && report.exitCode == ExitCodes.success;
    final exitCode = report.exitCode != ExitCodes.success
        ? report.exitCode
        : (blockers.isEmpty ? ExitCodes.success : ExitCodes.project);

    if (context.settings.json) {
      context.output.json({
        'schemaVersion': 1,
        'command': name,
        'ok': ok,
        'exitCode': exitCode,
        'project': env.projectName,
        'projectKind': env.projectKind.name,
        'declared': [
          for (final v in declaredVerdicts)
            {
              'package': v.descriptor.packageName,
              'status': v.status.name,
              'reasons': v.reasons,
            },
        ],
        'blockers': blockers,
        'warnings': warnings,
      });
    } else {
      context.output.line(
        'Check: ${env.projectName ?? "(unnamed)"} (${env.projectKindLabel})',
      );
      if (declaredVerdicts.isEmpty) {
        context.output.line('No Logixa packages declared in pubspec.yaml.');
      } else {
        for (final v in declaredVerdicts) {
          final tag = switch (v.status) {
            CompatibilityStatus.compatible => '[OK]',
            CompatibilityStatus.needsSetup => '[SETUP]',
            CompatibilityStatus.incompatible => '[BLOCKED]',
          };
          context.output.line('  $tag ${v.descriptor.packageName}');
          for (final reason in v.reasons) {
            context.output.line('      $reason');
          }
        }
      }
      if (ok) {
        context.output.line('Result: PASS');
      } else {
        context.output.error('Result: FAIL (${blockers.length} blocker(s))');
      }
    }

    return CommandResult(exitCode: exitCode);
  }
}

/// Inspects declared Logixa dependencies in the current project (and any
/// sibling workspace checkouts) to build the dependency & platform graph.
class GraphCommand extends CliCommand {
  /// Creates the `graph` command.
  const GraphCommand();

  @override
  String get name => 'graph';

  @override
  String get description =>
      'Show the modular independence graph and platform targets for Logixa packages.';

  @override
  Future<CommandResult> run(CliContext context, List<String> arguments) async {
    final declared = context.environment.projectDependencies;
    final packages = context.registry.packages;
    final knownNames = <String>{for (final p in packages) p.packageName};

    // Every package manifest that could be inspected in the discovered
    // workspace. Packages without a local checkout keep an empty edge list,
    // while failures are surfaced instead of silently reported as "no deps".
    final inspectedEdges = <String, List<String>>{};
    final failures = <String, String>{};

    final workspaceRoot = _findWorkspaceRoot(
      Directory(context.workingDirectory),
      knownNames,
    );
    if (workspaceRoot != null) {
      for (final pkg in packages) {
        final pubspecFile = File(
          '${workspaceRoot.path}${Platform.pathSeparator}${pkg.packageName}${Platform.pathSeparator}pubspec.yaml',
        );
        if (!pubspecFile.existsSync()) continue;
        try {
          inspectedEdges[pkg.packageName] = _readLogixaRuntimeDeps(
            pubspecFile,
            knownNames,
            excludeSelf: pkg.packageName,
          );
        } on Object catch (error) {
          // A malformed or unreadable manifest must never be treated as
          // "zero cross-package coupling verified".
          failures[pkg.packageName] = '$error';
        }
      }
    }

    final hasWorkspace = workspaceRoot != null;
    // Complete only when a workspace was found, at least one package manifest
    // was actually inspected, and every inspected manifest parsed cleanly.
    final analysisComplete =
        hasWorkspace && inspectedEdges.isNotEmpty && failures.isEmpty;
    final hasCoupling = inspectedEdges.values.any((deps) => deps.isNotEmpty);

    // Partial/incomplete analysis still reports the package catalog, but the
    // verdict is never promoted to a clean "no coupling" result.
    final mode = !hasWorkspace
        ? 'catalog'
        : (failures.isEmpty ? 'workspace' : 'workspaceIncomplete');
    final crossPackageCoupling = analysisComplete ? hasCoupling : null;

    final exitCode = !hasWorkspace || analysisComplete
        ? ExitCodes.success
        : ExitCodes.failure;

    if (context.settings.json) {
      context.output.json({
        'schemaVersion': 1,
        'command': name,
        'ok': analysisComplete || !hasWorkspace,
        'analysisMode': mode,
        'analysisComplete': analysisComplete,
        'workspaceRoot': workspaceRoot?.path,
        'crossPackageCoupling': crossPackageCoupling,
        if (failures.isNotEmpty)
          'analysisErrors': [
            for (final entry in failures.entries)
              {'package': entry.key, 'message': entry.value},
          ],
        'projectEdges': declared.toList()..sort(),
        'nodes': [
          for (final pkg in packages)
            {
              'id': pkg.id,
              'package': pkg.packageName,
              'platforms': [for (final p in pkg.platforms) p.name]..sort(),
              'dart': pkg.dartConstraint,
              if (pkg.flutterConstraint != null)
                'flutter': pkg.flutterConstraint,
              'requiresBackend': pkg.requiresBackend,
              'usedInProject': declared.contains(pkg.packageName),
              'dependsOnLogixa':
                  inspectedEdges[pkg.packageName] ?? const <String>[],
            },
        ],
      });
    } else {
      final summary = !hasWorkspace
          ? 'registry catalog; run inside packages root to inspect sibling manifests'
          : (failures.isNotEmpty
                ? 'INCOMPLETE ANALYSIS: ${failures.length} manifest(s) could not be parsed'
                : (!analysisComplete
                      ? 'no sibling manifests found to inspect'
                      : (hasCoupling
                            ? 'CROSS-PACKAGE COUPLING DETECTED'
                            : 'zero cross-package coupling verified')));
      context.output.line('Logixa Dependency Graph ($summary)');
      if (failures.isNotEmpty) {
        for (final entry in failures.entries) {
          context.output.line(
            '  ! ${entry.key}: manifest could not be parsed (${entry.value})',
          );
        }
      }
      context.output.line();
      for (final pkg in packages) {
        final platforms = (pkg.platforms.map((p) => p.name).toList()..sort())
            .join(', ');
        final usedMark = declared.contains(pkg.packageName) ? ' [USED]' : '';
        final deps = inspectedEdges[pkg.packageName];
        final depNote = deps != null && deps.isNotEmpty
            ? ' deps=${deps.join(",")}'
            : '';
        final backendMark = pkg.requiresBackend ? ' +backend' : '';
        context.output.line(
          '${pkg.packageName.padRight(22)} -> [$platforms$backendMark] '
          'dart:${pkg.dartConstraint}$usedMark$depNote',
        );
      }
      if (failures.isNotEmpty) {
        context.output.error('Result: FAIL (incomplete graph analysis)');
      }
    }

    return CommandResult(exitCode: exitCode);
  }

  /// Walks upward from [start] until a directory that contains at least two
  /// known package checkouts is found, stopping at the filesystem root.
  Directory? _findWorkspaceRoot(Directory start, Set<String> packageNames) {
    var current = start.absolute;
    while (true) {
      if (_isWorkspaceRoot(current, packageNames)) return current;
      final parent = current.parent;
      // At the filesystem root `parent.path == current.path`.
      if (parent.path == current.path) return null;
      current = parent;
    }
  }

  /// Whether [dir] looks like a Logixa workspace root (two or more known
  /// package manifests side by side).
  bool _isWorkspaceRoot(Directory dir, Set<String> packageNames) {
    var hits = 0;
    for (final name in packageNames) {
      final manifest = File(
        '${dir.path}${Platform.pathSeparator}$name${Platform.pathSeparator}pubspec.yaml',
      );
      if (manifest.existsSync()) {
        hits++;
        if (hits >= 2) return true;
      }
    }
    return false;
  }

  /// Reads the declared Logixa runtime dependencies from [pubspecFile].
  ///
  /// Throws when the manifest cannot be read, is not valid YAML, or is not a
  /// mapping, so callers can report incomplete analysis instead of a false
  /// "zero coupling" result.
  List<String> _readLogixaRuntimeDeps(
    File pubspecFile,
    Set<String> knownNames, {
    required String excludeSelf,
  }) {
    final parsed = loadYaml(pubspecFile.readAsStringSync());
    if (parsed is! YamlMap) {
      throw const FormatException('pubspec root is not a YAML mapping');
    }
    final deps = parsed['dependencies'];
    // A manifest without a `dependencies:` block is valid and has none.
    if (deps == null) return const <String>[];
    if (deps is! YamlMap) {
      throw const FormatException('`dependencies` is not a YAML mapping');
    }
    final found = <String>[];
    for (final key in deps.keys) {
      final name = key.toString();
      if (name != excludeSelf && knownNames.contains(name)) {
        found.add(name);
      }
    }
    found.sort();
    return found;
  }
}
