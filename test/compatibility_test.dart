import 'dart:io';

import 'package:logixa_cli/logixa_cli.dart';
import 'package:test/test.dart';

/// Scripted process runner: answers `dart --version` / `flutter --version`
/// without spawning real tools.
class FakeRunner implements ProcessRunner {
  FakeRunner({required this.outputs});

  final Map<String, ProcessResultData> outputs;

  @override
  Future<ProcessResultData> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    return outputs[executable] ??
        const ProcessResultData(exitCode: 127, stdout: '', stderr: 'not found');
  }
}

ProcessResultData version(String text) =>
    ProcessResultData(exitCode: 0, stdout: text, stderr: '');

void main() {
  group('CompatibilityEngine', () {
    final registry = LogixaRegistry.embedded();

    HostEnvironment env({
      String? dart = '3.14.2',
      String? flutter = '3.50.2',
      ProjectKind kind = ProjectKind.flutterApp,
      Set<String> deps = const {},
      String? projectSdk = '^3.13.0',
      String? projectFlutter,
    }) => HostEnvironment(
      operatingSystem: 'windows',
      dartVersion: dart,
      flutterVersion: flutter,
      workingDirectory: r'C:\work\app',
      projectKind: kind,
      projectName: 'app',
      projectSdkConstraint: projectSdk,
      projectFlutterConstraint: projectFlutter,
      projectDependencies: deps,
    );

    test('registry ships the six Logixa packages and the ecosystem note', () {
      expect(registry.packages, hasLength(6));
      expect(
        registry.packages.map((package) => package.packageName),
        containsAll([
          'logixa_design_system',
          'logixa_state',
          'logixa_db_sync',
          'logixa_math',
          'logixa_router',
          'logixa_logger',
        ]),
      );
      expect(registry.ecosystem.publishToPubDev, isFalse);
      expect(registry.ecosystem.packageName, 'logixa_ecosystem');
    });

    test('matrix marks pure Dart vs Flutter vs backend requirements', () {
      final matrix = registry.compatibilityMatrix.toList();
      final math = matrix.firstWhere(
        (row) => row.descriptor.packageName == 'logixa_math',
      );
      final design = matrix.firstWhere(
        (row) => row.descriptor.packageName == 'logixa_design_system',
      );
      final sync = matrix.firstWhere(
        (row) => row.descriptor.packageName == 'logixa_db_sync',
      );

      expect(math.pureDart, isTrue);
      expect(math.needsBackend, isFalse);
      expect(design.pureDart, isFalse);
      expect(design.flutter, isTrue);
      expect(sync.needsBackend, isTrue);
    });

    test(
      'incompatible Flutter version blocks design-system in a Flutter app',
      () {
        final engine = CompatibilityEngine(registry);
        final descriptor = registry.findPackage('design-system')!;
        final verdict = engine.evaluate(descriptor, env(flutter: '3.46.0'));
        expect(verdict.status, CompatibilityStatus.incompatible);
        expect(verdict.reasons.join(' '), contains('3.47.0'));
      },
    );

    test('Dart-only project cannot use Flutter-only packages', () {
      final engine = CompatibilityEngine(registry);
      final design = engine.evaluate(
        registry.findPackage('design-system')!,
        env(kind: ProjectKind.dartPackage, flutter: null),
      );
      expect(design.status, CompatibilityStatus.incompatible);

      final math = engine.evaluate(
        registry.findPackage('math')!,
        env(kind: ProjectKind.dartPackage, flutter: null),
      );
      expect(math.status, CompatibilityStatus.compatible);
    });

    test('backend package reports needsSetup instead of incompatible', () {
      final engine = CompatibilityEngine(registry);
      final verdict = engine.evaluate(registry.findPackage('db-sync')!, env());
      expect(verdict.status, CompatibilityStatus.needsSetup);
      expect(verdict.reasons.join(' '), contains('backend'));
    });

    test('db-sync is Flutter-only: a pure Dart server cannot resolve it', () {
      final engine = CompatibilityEngine(registry);
      final dbSync = registry.findPackage('db-sync')!;
      expect(dbSync.supportsDart, isFalse);
      expect(dbSync.supportsFlutter, isTrue);
      expect(dbSync.requiresBackend, isTrue);

      final verdict = engine.evaluate(
        dbSync,
        env(kind: ProjectKind.dartPackage, flutter: null),
      );
      expect(verdict.status, CompatibilityStatus.incompatible);
      expect(verdict.reasons.join(' '), contains('Flutter'));
    });

    test('a project without pubspec blocks every package', () {
      final engine = CompatibilityEngine(registry);
      final verdict = engine.evaluate(
        registry.findPackage('math')!,
        env(kind: ProjectKind.none),
      );
      expect(verdict.status, CompatibilityStatus.incompatible);
      expect(verdict.reasons.join(' '), contains('No pubspec.yaml'));
    });

    test(
      'a Flutter package without the Flutter SDK blocks in a Flutter app',
      () {
        final engine = CompatibilityEngine(registry);
        final verdict = engine.evaluate(
          registry.findPackage('design-system')!,
          env(flutter: null),
        );
        expect(verdict.status, CompatibilityStatus.incompatible);
        expect(verdict.reasons.join(' '), contains('Flutter is not installed'));
      },
    );

    test('a project that uses no Logixa package still gets a full matrix', () {
      final compatible = registry.compatibleWith(
        host: HostPlatform.flutter,
        dart: ToolVersion.tryParse('3.14.2'),
        flutter: ToolVersion.tryParse('3.50.2'),
      );
      expect(compatible, hasLength(6));
    });

    test('a non-overlapping project Dart range blocks resolution', () {
      final engine = CompatibilityEngine(registry);
      // Installed SDK satisfies everything, so the default env is compatible.
      expect(
        engine.evaluate(registry.findPackage('math')!, env()).status,
        CompatibilityStatus.compatible,
      );
      // The project pins Dart to <3.10 while the package needs ^3.13: the
      // installed SDK still works, but `pub get` cannot resolve the two
      // ranges, so the package is blocked rather than merely "needs setup".
      final mismatch = engine.evaluate(
        registry.findPackage('math')!,
        env(projectSdk: '>=3.5.0 <3.10.0'),
      );
      expect(mismatch.status, CompatibilityStatus.incompatible);
      expect(mismatch.reasons.join(' '), contains('environment.sdk'));
      expect(mismatch.reasons.join(' '), contains('pub get'));
    });

    test('adjacent project/package Dart ranges do not overlap', () {
      final engine = CompatibilityEngine(registry);
      // Package math needs ^3.13.0 (>=3.13.0 <4.0.0). A project range that
      // ends exactly at 3.13.0 is exclusive and shares no version with it.
      final boundary = engine.evaluate(
        registry.findPackage('math')!,
        env(projectSdk: '>=3.5.0 <3.13.0'),
      );
      expect(boundary.status, CompatibilityStatus.incompatible);

      // A range overlapping on the boundary version is still resolvable.
      final shared = engine.evaluate(
        registry.findPackage('math')!,
        env(projectSdk: '>=3.13.0 <3.14.0'),
      );
      expect(shared.status, CompatibilityStatus.compatible);
    });

    test('a project Flutter range outside the package range blocks', () {
      final engine = CompatibilityEngine(registry);
      final verdict = engine.evaluate(
        registry.findPackage('design-system')!,
        env(projectFlutter: '>=3.0.0 <3.47.0'),
      );
      expect(verdict.status, CompatibilityStatus.incompatible);
      expect(verdict.reasons.join(' '), contains('environment.flutter'));
    });

    test(
      'an unparsable project range is a manual review note, not a block',
      () {
        final engine = CompatibilityEngine(registry);
        final verdict = engine.evaluate(
          registry.findPackage('math')!,
          env(projectSdk: '>=3.13.0 <4.0.0 || ^3.12.0'),
        );
        expect(verdict.status, CompatibilityStatus.needsSetup);
        expect(verdict.reasons.join(' '), contains('could not be compared'));
      },
    );

    test('installed Dart below the package floor is a blocking verdict', () {
      final engine = CompatibilityEngine(registry);
      final verdict = engine.evaluate(
        registry.findPackage('design-system')!,
        env(dart: '3.12.0'),
      );
      expect(verdict.status, CompatibilityStatus.incompatible);
      expect(verdict.reasons.join(' '), contains('installed is 3.12.0'));
    });
  });

  group('EnvironmentProbe', () {
    test('detects a Flutter app from pubspec.yaml', () async {
      final temp = await Directory.systemTemp.createTemp('logixa_env_');
      addTearDown(() => temp.delete(recursive: true));
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo_app
environment:
  sdk: ^3.13.0
dependencies:
  flutter:
    sdk: flutter
  logixa_math: ^1.3.1
''');

      final probe = EnvironmentProbe(
        runner: FakeRunner(
          outputs: {
            'dart': version('Dart SDK version: 3.14.2 (stable)'),
            'flutter': version('Flutter 3.50.2 • channel stable'),
          },
        ),
        workingDirectoryOverride: temp,
      );
      final environment = await probe.probe();

      expect(environment.projectKind, ProjectKind.flutterApp);
      expect(environment.projectName, 'demo_app');
      expect(environment.projectSdkConstraint, '^3.13.0');
      expect(environment.projectDependencies, contains('logixa_math'));
      expect(environment.dartVersion, '3.14.2');
      expect(environment.flutterVersion, '3.50.2');
    });

    test('missing Flutter is reported as null, not thrown', () async {
      final temp = await Directory.systemTemp.createTemp('logixa_env_');
      addTearDown(() => temp.delete(recursive: true));
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: plain_dart
environment:
  sdk: ^3.13.0
''');

      final probe = EnvironmentProbe(
        runner: FakeRunner(
          outputs: {'dart': version('Dart SDK version: 3.14.2 (stable)')},
        ),
        workingDirectoryOverride: temp,
      );
      final environment = await probe.probe();

      expect(environment.projectKind, ProjectKind.dartPackage);
      expect(environment.projectName, 'plain_dart');
      expect(environment.flutterVersion, isNull);
    });

    test('a directory without pubspec is ProjectKind.none', () async {
      final temp = await Directory.systemTemp.createTemp('logixa_env_');
      addTearDown(() => temp.delete(recursive: true));

      final probe = EnvironmentProbe(
        runner: FakeRunner(
          outputs: {'dart': version('Dart SDK version: 3.14.2 (stable)')},
        ),
        workingDirectoryOverride: temp,
      );
      final environment = await probe.probe();
      expect(environment.projectKind, ProjectKind.none);
    });

    test('detects a Flutter plugin from its flutter: plugin section', () async {
      final temp = await Directory.systemTemp.createTemp('logixa_env_');
      addTearDown(() => temp.delete(recursive: true));
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: demo_plugin
environment:
  sdk: ^3.13.0
  flutter: ">=3.24.0"
dependencies:
  flutter:
    sdk: flutter
flutter:
  plugin:
    platforms:
      android:
        package: com.example.demo_plugin
''');
      final probe = EnvironmentProbe(
        runner: FakeRunner(
          outputs: {
            'dart': version('Dart SDK version: 3.14.2 (stable)'),
            'flutter': version('Flutter 3.50.2 • channel stable'),
          },
        ),
        workingDirectoryOverride: temp,
      );
      final environment = await probe.probe();
      expect(environment.projectKind, ProjectKind.flutterPlugin);
      expect(environment.projectFlutterConstraint, '>=3.24.0');
      expect(environment.isFlutterProject, isTrue);
    });

    test(
      'probe reports a tool problem instead of silently returning null',
      () async {
        final temp = await Directory.systemTemp.createTemp('logixa_env_');
        addTearDown(() => temp.delete(recursive: true));

        final probe = EnvironmentProbe(
          runner: FakeRunner(outputs: const {}),
          workingDirectoryOverride: temp,
        );
        final environment = await probe.probe();
        expect(environment.dartVersion, isNull);
        expect(environment.toolDetails.dart?.problem, contains('dart'));
        expect(environment.toolDetails.flutter?.problem, contains('flutter'));
      },
    );
  });
}
