import 'dart:io';

import 'package:logixa_cli/src/core/change_mode.dart';
import 'package:logixa_cli/src/core/command.dart';
import 'package:logixa_cli/src/core/context.dart';
import 'package:logixa_cli/src/core/errors.dart';
import 'package:logixa_cli/src/core/exit_codes.dart';
import 'package:logixa_cli/src/registry/pub_dev_client.dart';
import 'package:yaml/yaml.dart';

/// One Logixa dependency inspected by `logixa upgrade`.
class UpgradeEntry {
  /// Creates an upgrade entry.
  const UpgradeEntry({
    required this.package,
    required this.declared,
    required this.latest,
    required this.status,
    this.error,
  });

  /// Pub package name (`logixa_state`, ...).
  final String package;

  /// Version constraint written in `pubspec.yaml` (`any`, `^1.4.0`, ...).
  final String declared;

  /// Latest version published on pub.dev, or `null` when unknown.
  final String? latest;

  /// Classification of the entry (`up-to-date`, `outdated`, `unresolved`, ...).
  final String status;

  /// Why the latest version could not be determined, when it could not.
  final String? error;

  /// JSON-friendly view of this entry.
  Map<String, Object?> toJson() => <String, Object?>{
    'package': package,
    'declared': declared,
    'latest': latest,
    'status': status,
    if (error != null) 'error': error,
  };
}

/// Outcome of a pubspec rewrite.
class UpgradeWriteResult {
  /// Creates an upgrade write result.
  const UpgradeWriteResult({required this.content, required this.changed});

  /// Updated pubspec text (identical to the input when [changed] is false).
  final String content;

  /// Whether the text differs from the input.
  final bool changed;
}

/// Keeps the project's Logixa dependencies up to date.
///
/// `logixa upgrade` reads the `logixa_*` dependencies declared in
/// `pubspec.yaml`, asks pub.dev for the latest published version of each
/// (skipped with `--offline`), and reports which constraints are behind.
/// With `--apply` it rewrites the constraints to `^<latest>`; existing
/// formatting and comments are preserved. Nothing is written without
/// `--apply`.
class UpgradeCommand extends CliCommand {
  /// Creates the upgrade command.
  const UpgradeCommand();

  @override
  String get name => 'upgrade';

  @override
  String get description =>
      "Check the project's Logixa dependencies against pub.dev and "
      'optionally bump them.';

  @override
  String get usage => 'logixa upgrade [options]';

  @override
  ChangeMode get mode => ChangeMode.preview;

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
    final options = _parseArguments(arguments, usage: usage);

    final root = context.workingDirectory;
    final pubspecFile = File('$root${Platform.pathSeparator}pubspec.yaml');
    if (!pubspecFile.existsSync()) {
      throw ProjectError(
        'No pubspec.yaml found in "$root". Run "logixa upgrade" inside a '
        'project.',
      );
    }
    final source = pubspecFile.readAsStringSync();
    final declared = _logixaDependencies(source);
    if (declared.isEmpty) {
      context.output.json(<String, Object?>{
        'schemaVersion': 1,
        'command': name,
        'ok': true,
        'dryRun': !options.apply,
        'applied': false,
        'root': root,
        'entries': const <Object?>[],
        'changed': false,
      });
      if (!context.settings.json) {
        context.output.line(
          'No Logixa dependencies found in pubspec.yaml. '
          'Run "logixa init" to add them.',
        );
      }
      return const CommandResult.ok();
    }

    final log = context.log
      ..info(
        'upgrade.start',
        context: <String, Object?>{
          'packages': declared.keys.toList(),
          'apply': options.apply,
          'offline': context.settings.offline,
        },
      );

    // Offline mode never touches the network: every entry is unresolved.
    final client = context.settings.offline
        ? null
        : PubDevClient(offline: context.settings.offline);
    final entries = <UpgradeEntry>[];
    for (final MapEntry(key: package, value: constraint) in declared.entries) {
      if (client == null) {
        entries.add(
          UpgradeEntry(
            package: package,
            declared: constraint,
            latest: null,
            status: 'offline',
            error: 'Network disabled (--offline).',
          ),
        );
        continue;
      }
      final result = await client.latestVersionDetailed(package);
      switch (result) {
        case PubDevSuccess(:final version):
          entries.add(
            UpgradeEntry(
              package: package,
              declared: constraint,
              latest: version,
              status: classifyConstraint(constraint, version),
            ),
          );
        case PubDevError(:final failure):
          entries.add(
            UpgradeEntry(
              package: package,
              declared: constraint,
              latest: null,
              status: 'unresolved',
              error: failure.message,
            ),
          );
      }
    }

    var content = source;
    final outdated = <UpgradeEntry>[
      for (final entry in entries)
        if (entry.status == 'outdated' && entry.latest != null) entry,
    ];
    var applied = false;
    if (options.apply && outdated.isNotEmpty) {
      for (final entry in outdated) {
        content = rewriteLogixaConstraint(
          content,
          package: entry.package,
          version: '^${entry.latest}',
        );
      }
      if (content != source) {
        pubspecFile.writeAsStringSync(content);
        applied = true;
        log.info(
          'upgrade.applied',
          context: <String, Object?>{
            'packages': <String>[for (final entry in outdated) entry.package],
          },
        );
      }
    }

    final upToDate = entries.where((e) => e.status == 'up-to-date').length;
    context.output.json(<String, Object?>{
      'schemaVersion': 1,
      'command': name,
      'ok': true,
      'dryRun': !options.apply,
      'applied': applied,
      'root': root,
      'entries': <Object?>[for (final entry in entries) entry.toJson()],
      'changed': applied,
    });
    if (!context.settings.json) {
      final output = context.output
        ..line(
          applied
              ? 'Upgraded ${outdated.length} Logixa dependencies in pubspec.yaml'
              : 'Logixa dependencies in $root',
        )
        ..line();
      for (final entry in entries) {
        final latest = entry.latest ?? 'unknown';
        output.line(
          '  ${entry.package.padRight(24)} ${entry.status.padRight(11)} '
          'declared ${entry.declared}, latest $latest',
        );
        if (entry.error != null) {
          output.line('      ${entry.error}');
        }
      }
      output.line();
      if (options.apply && outdated.isNotEmpty) {
        output.line('Next: dart pub get');
      } else if (!options.apply && outdated.isNotEmpty) {
        output.line(
          'Run "logixa upgrade --apply" to update pubspec.yaml, then '
          '"dart pub get".',
        );
      } else if (outdated.isEmpty) {
        output.line(
          upToDate == entries.length
              ? 'Everything is up to date.'
              : 'Nothing to upgrade automatically.',
        );
      }
    }
    log.info(
      'upgrade.done',
      context: <String, Object?>{
        'outdated': outdated.length,
        'applied': applied,
      },
    );
    return CommandResult(exitCode: ExitCodes.success, changed: applied);
  }
}

/// Classifies [constraint] (as written in `pubspec.yaml`) against [latest].
///
/// * `up-to-date` — the constraint already allows [latest] (for example
///   `^1.4.0` with `1.5.0`, `^1.5.0` with `1.5.2`, or `any`).
/// * `outdated` — the constraint has an upper bound at or below [latest]
///   (`^1.4.0` with `2.0.0`, `^0.4.0` with `0.5.0`).
/// * `ahead` — the constraint's lower bound is above [latest] (a pre-release
///   or unpublished version pinned locally).
/// * `unresolved` — the constraint is not a form this check understands
///   (path, git or SDK dependencies are reported as-is by the caller).
String classifyConstraint(String constraint, String latest) {
  final current = _tryParse(latest);
  if (current == null) return 'unresolved';
  final trimmed = constraint.trim();
  if (trimmed == 'any' || trimmed == '') return 'up-to-date';

  // Versions are compared through a zero-padded, fixed-width string key
  // (`"0000000001.0000000004.0000000000"`) so ordering is a plain
  // `String.compareTo` and does not depend on numeric branch logic.
  var lower = current;
  _SemVer? upper;
  if (trimmed.startsWith('^')) {
    final floor = _tryParse(trimmed.substring(1).trim());
    if (floor == null) return 'unresolved';
    lower = floor;
    // Caret means ">=floor <next breaking version": the next major for 1.x+,
    // the next minor for 0.x, and the next patch for 0.0.x.
    if (floor.major > 0) {
      upper = _SemVer(floor.major + 1, 0, 0);
    } else if (floor.minor > 0) {
      upper = _SemVer(0, floor.minor + 1, 0);
    } else {
      upper = _SemVer(0, 0, floor.patch + 1);
    }
  } else if (trimmed.startsWith('>=') && trimmed.contains('<')) {
    final parts = trimmed.split('<');
    final low = _tryParse(parts.first.substring(2).trim());
    final high = _tryParse(parts.last.trim());
    if (low == null || high == null) return 'unresolved';
    lower = low;
    upper = high;
  } else if (trimmed.startsWith('>=')) {
    final low = _tryParse(trimmed.substring(2).trim());
    if (low == null) return 'unresolved';
    lower = low;
  } else {
    // A bare version or an exact pin.
    final pinned = _tryParse(trimmed);
    if (pinned == null) return 'unresolved';
    final order = pinned.key.compareTo(current.key);
    return order < 0 ? 'outdated' : 'ahead';
  }

  final lowerOrder = current.key.compareTo(lower.key);
  if (lowerOrder < 0) return 'ahead';
  if (upper != null && current.key.compareTo(upper.key) >= 0) {
    return 'outdated';
  }
  return 'up-to-date';
}

final class _SemVer {
  const _SemVer(this.major, this.minor, this.patch);

  final int major;
  final int minor;
  final int patch;

  /// Fixed-width sortable key: zero-padding every component makes the
  /// lexicographic order of the key equal the semantic-version order.
  String get key =>
      '${major.toString().padLeft(10, '0')}.'
      '${minor.toString().padLeft(10, '0')}.'
      '${patch.toString().padLeft(10, '0')}';
}

_SemVer? _tryParse(String value) {
  final match = RegExp(r'^(\d+)\.(\d+)\.(\d+)').firstMatch(value.trim());
  if (match == null) return null;
  return _SemVer(
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
  );
}

/// Reads the `logixa_*` dependencies declared under `dependencies:`.
///
/// Each value is the constraint as written (`any`, `^1.4.0`, ...); path, git
/// and SDK entries are rendered as `path`, `git` or `sdk` so they are never
/// rewritten.
Map<String, String> _logixaDependencies(String pubspecText) {
  final Object? document;
  try {
    document = loadYaml(pubspecText);
  } on YamlException catch (error) {
    throw ProjectError('pubspec.yaml is not valid YAML: ${error.message}');
  }
  if (document is! Map) {
    throw const ProjectError('pubspec.yaml is not a YAML mapping.');
  }
  final dependencies = document['dependencies'];
  if (dependencies is! Map) return <String, String>{};
  final result = <String, String>{};
  for (final entry in dependencies.entries) {
    final key = entry.key;
    if (key is! String || !key.startsWith('logixa_')) continue;
    final value = entry.value;
    if (value is String) {
      result[key] = value;
    } else if (value is Map && value.containsKey('path')) {
      result[key] = 'path';
    } else if (value is Map && value.containsKey('git')) {
      result[key] = 'git';
    } else if (value is Map && value.containsKey('sdk')) {
      result[key] = 'sdk';
    } else {
      result[key] = 'unresolved';
    }
  }
  return result;
}

/// Rewrites the constraint of [package] under `dependencies:` to [version].
///
/// Only the constraint line of [package] is replaced; comments, ordering and
/// every other line are kept byte-for-byte. Returns [content] unchanged when
/// the package is not declared as a simple constraint (path/git/sdk entries
/// are never touched).
String rewriteLogixaConstraint(
  String content, {
  required String package,
  required String version,
}) {
  final eol = content.contains('\r\n') ? '\r\n' : '\n';
  final lines = content.replaceAll('\r\n', '\n').split('\n');
  var inDependencies = false;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line == 'dependencies:' || line.startsWith('dependencies:')) {
      inDependencies = true;
      continue;
    }
    if (!inDependencies) continue;
    // A non-indented line ends the dependencies block.
    if (line.trim().isNotEmpty &&
        !line.startsWith(' ') &&
        !line.startsWith('\t')) {
      break;
    }
    final match = RegExp('^(\\s+)${RegExp.escape(package)}\\s*:(.*)\$')
        .firstMatch(line);
    if (match == null) continue;
    final rest = match.group(2)!.trim();
    // Only plain `pkg: constraint` lines are rewritten; inline maps
    // (`pkg: {path: ...}`) and block maps (`pkg:` followed by indented keys)
    // are left untouched.
    if (rest.isEmpty || rest.startsWith('{')) return content;
    final commentIndex = rest.indexOf(' #');
    final comment = commentIndex >= 0 ? rest.substring(commentIndex) : '';
    lines[i] = '${match.group(1)}$package: $version$comment';
    return lines.join(eol);
  }
  return content;
}

final class _ParsedUpgrade {
  const _ParsedUpgrade({required this.apply});

  final bool apply;
}

_ParsedUpgrade _parseArguments(
  List<String> arguments, {
  required String usage,
}) {
  var apply = false;
  for (final argument in arguments) {
    switch (argument) {
      case '--apply':
        apply = true;
      default:
        if (argument.startsWith('-')) {
          throw UsageError('Unknown option "$argument".', usage: usage);
        }
        throw UsageError(
          'Unexpected argument "$argument". Usage: $usage',
          usage: usage,
        );
    }
  }
  return _ParsedUpgrade(apply: apply);
}

const String _help = '''
Usage: logixa upgrade [options]

Reads the logixa_* dependencies in pubspec.yaml, compares them with the
latest versions on pub.dev and reports which ones are behind.

Options:
  --apply       Rewrite outdated constraints to ^<latest> (default: preview)
  --offline     Do not access pub.dev; every package is reported offline
  --json        Machine-readable output
  --help, -h    Show this help

Examples:
  logixa upgrade
  logixa upgrade --apply
  logixa upgrade --offline --json
''';
