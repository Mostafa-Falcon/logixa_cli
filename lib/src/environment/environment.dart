import 'dart:io';

import 'package:logixa_cli/src/environment/process_runner.dart';
import 'package:logixa_cli/src/environment/version.dart';
import 'package:yaml/yaml.dart';

/// The three recognised project shapes a working directory can have.
enum ProjectKind {
  /// A Flutter application package (`flutter: sdk: flutter` in pubspec).
  flutterApp,

  /// A pure Dart package with a `pubspec.yaml`.
  dartPackage,

  /// A directory without a `pubspec.yaml`.
  none,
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

  /// Parsed [dartVersion], if the tool is installed.
  ToolVersion? get dart =>
      dartVersion == null ? null : ToolVersion.tryParse(dartVersion!);

  /// Parsed [flutterVersion], if the tool is installed.
  ToolVersion? get flutter =>
      flutterVersion == null ? null : ToolVersion.tryParse(flutterVersion!);

  /// Whether the project declares `flutter` in its dependency section.
  bool get isFlutterProject => projectKind == ProjectKind.flutterApp;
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

  Future<String?> _toolVersion(String executable, List<String> args) async {
    final command = executableOverrides[executable] ?? executable;
    final result = await runner.run(command, args);
    if (!result.succeeded) return null;
    final match = RegExp(r'(\d+\.\d+\.\d+)').firstMatch(result.combined);
    return match?.group(1);
  }

  /// Runs all probes and returns the snapshot.
  Future<HostEnvironment> probe() async {
    final directory = workingDirectoryOverride ?? Directory.current;

    final dartVersion = await _toolVersion('dart', ['--version']);
    final flutterVersion = await _toolVersion('flutter', ['--version']);

    final pubspec = _readPubspec(directory);
    return HostEnvironment(
      operatingSystem: Platform.operatingSystem,
      dartVersion: dartVersion,
      flutterVersion: flutterVersion,
      workingDirectory: directory.path,
      projectKind: pubspec.kind,
      projectName: pubspec.name,
      projectSdkConstraint: pubspec.sdkConstraint,
      projectFlutterConstraint: pubspec.flutterConstraint,
      projectDependencies: pubspec.logixaDependencies,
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
      var isFlutter = false;
      if (dependencies is Map) {
        final names = <String>{};
        dependencies.forEach((key, value) {
          if (key is String) names.add(key);
          // `flutter:\n  sdk: flutter` is the standard Flutter marker.
          if (key == 'flutter' && value is Map && value['sdk'] == 'flutter') {
            isFlutter = true;
          }
        });
        logixa = names.where((key) => key.startsWith('logixa_')).toSet();
      }

      return _PubspecInfo(
        kind: isFlutter ? ProjectKind.flutterApp : ProjectKind.dartPackage,
        name: name is String ? name : null,
        sdkConstraint: environment is Map && environment['sdk'] is String
            ? environment['sdk'] as String
            : null,
        flutterConstraint:
            environment is Map && environment['flutter'] is String
            ? environment['flutter'] as String
            : null,
        logixaDependencies: logixa,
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
  });

  const _PubspecInfo.none()
    : kind = ProjectKind.none,
      name = null,
      sdkConstraint = null,
      flutterConstraint = null,
      logixaDependencies = const {};

  final ProjectKind kind;
  final String? name;
  final String? sdkConstraint;
  final String? flutterConstraint;
  final Set<String> logixaDependencies;
}
