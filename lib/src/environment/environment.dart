import 'dart:async';
import 'dart:io';

import 'package:logixa_cli/src/environment/process_runner.dart';
import 'package:logixa_cli/src/environment/version.dart';
import 'package:yaml/yaml.dart';

/// The project shapes a working directory can have.
enum ProjectKind {
  /// A Flutter application (`flutter: sdk: flutter` in `dependencies`).
  flutterApp,

  /// A Flutter plugin or package that has a `flutter:` section in its
  /// pubspec but does not depend on the Flutter SDK as an app does.
  flutterPlugin,

  /// A pure Dart package with a `pubspec.yaml`.
  dartPackage,

  /// A directory without a `pubspec.yaml`.
  none,
}

/// Tool probe outcomes captured once per invocation.
class ToolDetails {
  /// Creates tool details.
  const ToolDetails({this.dart, this.flutter});

  /// Outcome of the Dart probe.
  final ToolProbeResult? dart;

  /// Outcome of the Flutter probe.
  final ToolProbeResult? flutter;
}

/// Result of probing the host machine and the working directory.
///
/// Every field is nullable or boolean on purpose: a missing Flutter SDK or
/// unreadable pubspec is reported as data, never as a thrown exception, so
/// `logixa doctor` can keep diagnosing the rest of the environment.
class HostEnvironment {
  /// Creates an environment snapshot.
  const HostEnvironment({
    required this.operatingSystem,
    required this.dartVersion,
    required this.flutterVersion,
    required this.workingDirectory,
    required this.projectKind,
    required this.projectName,
    required this.projectSdkConstraint,
    required this.projectFlutterConstraint,
    required this.projectDependencies,
    this.projectHasFlutterPlugin = false,
    this.projectHasExecutables = false,
    this.projectHasIntegrationTests = false,
    this.toolDetails = const ToolDetails(),
  });

  /// Operating system name (`windows`, `linux`, `macos`).
  final String operatingSystem;

  /// Dart SDK version reported by `dart --version`, if available.
  final String? dartVersion;

  /// Flutter SDK version reported by `flutter --version`, if available.
  final String? flutterVersion;

  /// Absolute path of the directory being inspected.
  final String workingDirectory;

  /// Detected project shape.
  final ProjectKind projectKind;

  /// `name:` from `pubspec.yaml`, if present.
  final String? projectName;

  /// `environment: sdk:` constraint from `pubspec.yaml`, if present.
  final String? projectSdkConstraint;

  /// `environment: flutter:` constraint from `pubspec.yaml`, if present.
  final String? projectFlutterConstraint;

  /// Which of the Logixa packages are already declared as dependencies.
  final Set<String> projectDependencies;

  /// Whether `pubspec.yaml` declares `flutter: plugin:`.
  final bool projectHasFlutterPlugin;

  /// Whether `pubspec.yaml` declares `executables:` or an `example/` app.
  final bool projectHasExecutables;

  /// Whether the project has a `integration_test/` directory.
  final bool projectHasIntegrationTests;

  /// Deterministic diagnostics for the host tools (version or failure reason).
  final ToolDetails toolDetails;

  /// Parsed [dartVersion], if the tool is installed.
  ToolVersion? get dart =>
      dartVersion == null ? null : ToolVersion.tryParse(dartVersion!);

  /// Parsed [flutterVersion], if the tool is installed.
  ToolVersion? get flutter =>
      flutterVersion == null ? null : ToolVersion.tryParse(flutterVersion!);

  /// Whether the project depends on the Flutter SDK.
  bool get isFlutterProject =>
      projectKind == ProjectKind.flutterApp ||
      (projectKind == ProjectKind.flutterPlugin &&
          projectFlutterConstraint != null);

  /// Human label used in doctor output.
  String get projectKindLabel => switch (projectKind) {
    ProjectKind.flutterApp => 'Flutter application',
    ProjectKind.flutterPlugin => 'Flutter package/plugin',
    ProjectKind.dartPackage =>
      projectHasExecutables ? 'Pure Dart CLI/package' : 'Pure Dart package',
    ProjectKind.none => 'No project',
  };
}

/// Reports one tool probe outcome (version or why it failed).
class ToolProbeResult {
  /// Creates a probe result.
  const ToolProbeResult({required this.version, this.problem});

  /// Parsed version string (`3.14.2`), or `null` when the tool is unusable.
  final String? version;

  /// Explanation when the tool could not be used (missing, timed out, ...).
  final String? problem;
}

/// Probes the host tools and reads the working directory's `pubspec.yaml`.
class EnvironmentProbe {
  /// Creates a probe with injectable process runner and file reader.
  EnvironmentProbe({
    this.runner = const IoProcessRunner(),
    this.executableOverrides = const {},
    this.workingDirectoryOverride,
  });

  /// Process runner used to probe Dart and Flutter.
  final ProcessRunner runner;

  /// Executable names to use instead of `dart`/`flutter` (for tests).
  final Map<String, String> executableOverrides;

  /// Directory to inspect instead of `Directory.current`.
  final Directory? workingDirectoryOverride;

  Future<ToolProbeResult> _toolVersion(
    String executable,
    List<String> args, {
    String argumentHint = '',
  }) async {
    final command = executableOverrides[executable] ?? executable;
    final result = await runner.run(command, args);
    if (!result.succeeded) {
      final detail = result.stderr.trim().isNotEmpty
          ? result.stderr.trim().split('\n').first
          : 'exit code ${result.exitCode}';
      return ToolProbeResult(
        version: null,
        problem: '$executable $argumentHint failed: $detail',
      );
    }
    final match = RegExp(r'(\d+\.\d+\.\d+)').firstMatch(result.combined);
    if (match == null) {
      return ToolProbeResult(
        version: null,
        problem: '$executable produced no version number.',
      );
    }
    return ToolProbeResult(version: match.group(1));
  }

  /// Runs all tool probes and returns their raw results.
  Future<({ToolProbeResult dart, ToolProbeResult flutter})> probeTools() async {
    final dart = await _toolVersion('dart', ['--version']);
    final flutter = await _toolVersion('flutter', [
      '--version',
    ], argumentHint: '--version');
    return (dart: dart, flutter: flutter);
  }

  /// Runs all probes and returns the snapshot.
  Future<HostEnvironment> probe() async {
    final directory = workingDirectoryOverride ?? Directory.current;
    final tools = await probeTools();
    final pubspec = _readPubspec(directory);
    return HostEnvironment(
      operatingSystem: Platform.operatingSystem,
      dartVersion: tools.dart.version,
      flutterVersion: tools.flutter.version,
      workingDirectory: directory.path,
      projectKind: pubspec.kind,
      projectName: pubspec.name,
      projectSdkConstraint: pubspec.sdkConstraint,
      projectFlutterConstraint: pubspec.flutterConstraint,
      projectDependencies: pubspec.logixaDependencies,
      projectHasFlutterPlugin: pubspec.hasFlutterPlugin,
      projectHasExecutables: pubspec.hasExecutables,
      projectHasIntegrationTests: Directory(
        '${directory.path}${Platform.pathSeparator}integration_test',
      ).existsSync(),
      toolDetails: ToolDetails(dart: tools.dart, flutter: tools.flutter),
    );
  }

  _PubspecInfo _readPubspec(Directory directory) {
    final file = File('${directory.path}${Platform.pathSeparator}pubspec.yaml');
    if (!file.existsSync()) return const _PubspecInfo.none();

    try {
      final doc = loadYaml(file.readAsStringSync());
      if (doc is! Map) return const _PubspecInfo.none();

      final name = doc['name'];
      final environment = doc['environment'];
      final dependencies = doc['dependencies'];

      var logixa = const <String>{};
      var usesFlutter = false;
      if (dependencies is Map) {
        final names = <String>{};
        dependencies.forEach((key, value) {
          if (key is String) names.add(key);
          // `flutter:\n  sdk: flutter` is the standard Flutter marker.
          if (key == 'flutter' && value is Map && value['sdk'] == 'flutter') {
            usesFlutter = true;
          }
        });
        logixa = names.where((key) => key.startsWith('logixa_')).toSet();
      }

      final hasFlutterPlugin =
          doc['flutter'] is Map && (doc['flutter'] as Map)['plugin'] is Map;
      final hasExecutables =
          (doc['executables'] is Map &&
              (doc['executables'] as Map).isNotEmpty) ||
          doc['executables'] is List;

      // `flutter: plugin:` is checked first: a plugin also depends on the
      // Flutter SDK, but it is not an application.
      final ProjectKind kind;
      if (hasFlutterPlugin) {
        kind = ProjectKind.flutterPlugin;
      } else if (usesFlutter) {
        kind = ProjectKind.flutterApp;
      } else if (doc['flutter'] is Map) {
        kind = ProjectKind.flutterPlugin;
      } else {
        kind = ProjectKind.dartPackage;
      }

      return _PubspecInfo(
        kind: kind,
        name: name is String ? name : null,
        sdkConstraint: environment is Map && environment['sdk'] is String
            ? environment['sdk'] as String
            : null,
        flutterConstraint:
            environment is Map && environment['flutter'] is String
            ? environment['flutter'] as String
            : null,
        logixaDependencies: logixa,
        hasFlutterPlugin: hasFlutterPlugin,
        hasExecutables: hasExecutables,
      );
    } on Object {
      // A corrupt or unreadable pubspec must not crash diagnosis.
      return const _PubspecInfo.none();
    }
  }
}

class _PubspecInfo {
  const _PubspecInfo({
    required this.kind,
    required this.name,
    required this.sdkConstraint,
    required this.flutterConstraint,
    required this.logixaDependencies,
    required this.hasFlutterPlugin,
    required this.hasExecutables,
  });

  const _PubspecInfo.none()
    : kind = ProjectKind.none,
      name = null,
      sdkConstraint = null,
      flutterConstraint = null,
      logixaDependencies = const {},
      hasFlutterPlugin = false,
      hasExecutables = false;

  final ProjectKind kind;
  final String? name;
  final String? sdkConstraint;
  final String? flutterConstraint;
  final Set<String> logixaDependencies;
  final bool hasFlutterPlugin;
  final bool hasExecutables;
}
