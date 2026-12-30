import 'dart:convert';
import 'dart:io';

import 'package:logixa_cli/logixa_cli.dart';
import 'package:test/test.dart';

/// Scripted runner used to avoid spawning real Dart/Flutter processes.
class FakeRunner implements ProcessRunner {
  FakeRunner({this.dart = 'Dart SDK version: 3.14.2 (stable)', this.flutter});

  final String dart;
  final String? flutter;

  @override
  Future<ProcessResultData> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    switch (executable) {
      case 'dart':
        return ProcessResultData(exitCode: 0, stdout: dart, stderr: '');
      case 'flutter':
        final version = flutter;
        if (version == null) {
          return const ProcessResultData(
            exitCode: 127,
            stdout: '',
            stderr: 'flutter not found',
          );
        }
        return ProcessResultData(exitCode: 0, stdout: version, stderr: '');
      default:
        return const ProcessResultData(exitCode: 127, stdout: '', stderr: '');
    }
  }
}

/// Runs one CLI invocation in-process against a temp working directory.
Future<({int exitCode, BufferOutputSink output})> runCli(
  List<String> arguments, {
  String? dart = 'Dart SDK version: 3.14.2 (stable)',
  String? flutter = 'Flutter 3.50.2 • channel stable',
  String? pubspec,
  bool json = false,
  String? registryPath,
}) async {
  final temp = await Directory.systemTemp.createTemp('logixa_cmd_');
  addTearDown(() => temp.delete(recursive: true));
  if (pubspec != null) {
    File('${temp.path}/pubspec.yaml').writeAsStringSync(pubspec);
  }
  final output = BufferOutputSink();
  final cli = LogixaCli(
    environmentProbe: EnvironmentProbe(
      runner: FakeRunner(dart: dart ?? '', flutter: flutter),
      workingDirectoryOverride: temp,
    ),
    outputFactory: (_) => output,
  );
  final exitCode = await cli.run([
    ...arguments,
    if (registryPath != null) ...['--registry', registryPath],
    if (json) '--json',
  ]);
  return (exitCode: exitCode, output: output);
}

void main() {
  group('global options', () {
    test('--version prints the CLI version and exits 0', () async {
      final result = await runCli(['--version']);
      expect(result.exitCode, ExitCodes.success);
      expect(result.output.lines.first, contains('0.3.1'));
    });

    test('no arguments prints help and exits with usage error', () async {
      final result = await runCli([]);
      expect(result.exitCode, ExitCodes.usage);
      expect(result.output.lines.join('\n'), contains('Commands:'));
    });

    test('--help lists every command', () async {
      final result = await runCli(['--help']);
      expect(result.exitCode, ExitCodes.success);
      final help = result.output.lines.join('\n');
      expect(help, contains('list'));
      expect(help, contains('info'));
      expect(help, contains('doctor'));
    });

    test('unknown command gives a usage error (human and JSON)', () async {
      final human = await runCli(['frobnicate']);
      expect(human.exitCode, ExitCodes.usage);
      expect(human.output.errors.join('\n'), contains('Unknown command'));

      final json = await runCli(['frobnicate'], json: true);
      expect(json.exitCode, ExitCodes.usage);
      final payload = json.output.payloads.single as Map<String, Object?>;
      expect((payload['error']! as Map)['code'], 'usage');
    });
  });

  group('list and info', () {
    test('list --json returns the six registry packages', () async {
      final result = await runCli(['list'], json: true);
      expect(result.exitCode, ExitCodes.success);
      final payload = result.output.payloads.single as Map<String, Object?>;
      final packages = payload['packages']! as List<dynamic>;
      expect(packages, hasLength(6));
      expect(
        packages.map((package) => (package as Map)['package']),
        containsAll([
          'logixa_design_system',
          'logixa_state',
          'logixa_db_sync',
          'logixa_math',
          'logixa_router',
          'logixa_logger',
        ]),
      );
    });

    test('list human output prints every package line', () async {
      final result = await runCli(['list']);
      expect(result.exitCode, ExitCodes.success);
      final text = result.output.lines.join('\n');
      expect(text, contains('logixa_design_system'));
      expect(text, contains('logixa_db_sync'));
    });

    test('info accepts both the short id and the pub name', () async {
      for (final query in ['design-system', 'logixa_design_system']) {
        final result = await runCli(['info', query], json: true);
        expect(result.exitCode, ExitCodes.success);
        final payload = result.output.payloads.single as Map<String, Object?>;
        final package = payload['package']! as Map<String, dynamic>;
        expect(package['id'], 'design-system');
      }
    });

    test('info without a package is a usage error', () async {
      final result = await runCli(['info'], json: true);
      expect(result.exitCode, ExitCodes.usage);
    });

    test('info for an unknown package is a usage error', () async {
      final result = await runCli(['info', 'nope']);
      expect(result.exitCode, ExitCodes.usage);
      expect(result.output.errors.join('\n'), contains('Unknown package'));
    });
  });

  group('doctor', () {
    test(
      'a plain Dart project with no Logixa packages still diagnoses',
      () async {
        final result = await runCli(
          ['doctor'],
          flutter: null,
          pubspec: 'name: plain\nenvironment:\n  sdk: ^3.13.0\n',
          json: true,
        );
        expect(result.exitCode, ExitCodes.success);
        final payload = result.output.payloads.single as Map<String, Object?>;
        expect(payload['ok'], isTrue);
        final project = payload['project']! as Map<String, dynamic>;
        expect(project['kind'], 'dartPackage');
        expect(project['dependencies'], isEmpty);
        final checks = payload['checks']! as List<dynamic>;
        final flutterCheck = checks.firstWhere(
          (check) => (check as Map)['name'] == 'flutter-sdk',
        ) as Map<String, dynamic>;
        expect(flutterCheck['status'], 'skip');
      },
    );

    test('a Flutter app without Flutter SDK reports a failed check', () async {
      final result = await runCli(
        ['doctor'],
        flutter: null,
        pubspec: '''
name: app
environment:
  sdk: ^3.13.0
dependencies:
  flutter:
    sdk: flutter
''',
        json: true,
      );
      final payload = result.output.payloads.single as Map<String, Object?>;
      final checks = payload['checks']! as List<dynamic>;
      final flutterCheck = checks.firstWhere(
        (check) => (check as Map)['name'] == 'flutter-sdk',
      ) as Map<String, dynamic>;
      expect(flutterCheck['status'], 'fail');
    });

    test('human doctor output prints the report header and result', () async {
      final result = await runCli([
        'doctor',
      ], pubspec: 'name: plain\nenvironment:\n  sdk: ^3.13.0\n');
      expect(result.exitCode, ExitCodes.success);
      final text = result.output.lines.join('\n');
      expect(text, contains('LOGIXA / DOCTOR'));
      expect(text, contains('Result:'));
      expect(text, contains('Compatibility:'));
    });

    test(
      'doctor JSON includes per-package verdicts and recommendations',
      () async {
        final result = await runCli(
          ['doctor'],
          flutter: null,
          pubspec: 'name: plain\nenvironment:\n  sdk: ^3.13.0\n',
          json: true,
        );
        expect(result.exitCode, ExitCodes.success);
        final payload = result.output.payloads.single as Map<String, Object?>;
        final compatibility = payload['compatibility']! as Map<String, dynamic>;
        final packages = compatibility['packages']! as List<dynamic>;
        expect(packages, hasLength(6));
        final byName = {
          for (final entry in packages)
            (entry as Map<String, dynamic>)['package'] as String: entry,
        };
        expect(byName['logixa_math']!['status'], 'compatible');
        expect(byName['logixa_design_system']!['status'], 'incompatible');
        expect(
          (byName['logixa_design_system']!['reasons']! as List<dynamic>).join(
            ' ',
          ),
          contains('Flutter'),
        );
        final recommendations = payload['recommendations']! as List<dynamic>;
        expect(recommendations, contains('logixa_math'));
        expect(recommendations, isNot(contains('logixa_design_system')));
      },
    );

    test(
      'doctor flags a project whose Dart constraint excludes the package',
      () async {
        final result = await runCli(
          ['doctor'],
          flutter: null,
          pubspec: 'name: pinned\nenvironment:\n  sdk: ">=3.5.0 <3.10.0"\n',
          json: true,
        );
        expect(result.exitCode, ExitCodes.success);
        final payload = result.output.payloads.single as Map<String, Object?>;
        final fixes = payload['fixes']! as List<dynamic>;
        expect(fixes.join(' '), contains('environment.sdk'));
        final checks = payload['checks']! as List<dynamic>;
        final constraint = checks.firstWhere(
          (check) => (check as Map)['name'] == 'project-dart-constraint',
        ) as Map<String, dynamic>;
        expect(constraint['status'], 'warn');
      },
    );

    test('doctor without a pubspec blocks every package', () async {
      final result = await runCli(['doctor'], json: true);
      expect(result.exitCode, ExitCodes.success);
      final payload = result.output.payloads.single as Map<String, Object?>;
      final compatibility = payload['compatibility']! as Map<String, dynamic>;
      expect(compatibility['compatible'], 0);
      expect(compatibility['incompatible'], 6);
      final packages = compatibility['packages']! as List<dynamic>;
      for (final entry in packages) {
        expect((entry as Map<String, dynamic>)['status'], 'incompatible');
      }
      final project = payload['project']! as Map<String, dynamic>;
      expect(project['kind'], 'none');
    });

    test(
      'doctor blocks all packages when the installed Dart is too old',
      () async {
        final result = await runCli(
          ['doctor'],
          dart: 'Dart SDK version: 3.7.0 (stable)',
          pubspec: 'name: plain\nenvironment:\n  sdk: ^3.7.0\n',
          json: true,
        );
        final payload = result.output.payloads.single as Map<String, Object?>;
        final compatibility = payload['compatibility']! as Map<String, dynamic>;
        expect(compatibility['compatible'], 0);
        expect(compatibility['incompatible'], 6);
        final packages = compatibility['packages']! as List<dynamic>;
        for (final entry in packages) {
          expect((entry as Map<String, dynamic>)['status'], 'incompatible');
        }
      },
    );

    test(
      'doctor marks a project whose SDK constraint conflicts as blocked',
      () async {
        final result = await runCli(
          ['doctor'],
          flutter: null,
          pubspec: 'name: pinned\nenvironment:\n  sdk: ">=3.5.0 <3.10.0"\n',
          json: true,
        );
        final payload = result.output.payloads.single as Map<String, Object?>;
        final compatibility = payload['compatibility']! as Map<String, dynamic>;
        final packages = compatibility['packages']! as List<dynamic>;
        final byName = {
          for (final entry in packages)
            (entry as Map<String, dynamic>)['package'] as String: entry,
        };
        expect(byName['logixa_math']!['status'], 'incompatible');
        expect(
          (byName['logixa_math']!['reasons']! as List<dynamic>).join(' '),
          contains('environment.sdk'),
        );
        // Every package needs Dart 3.13+ except logixa_state (^3.8.0); the
        // project pins <3.10.0, so the 3.13+ range does not overlap and the
        // Flutter packages block on the missing Flutter SDK.
        expect(compatibility['incompatible'], 5);
        expect(compatibility['compatible'], 1);
        for (final name in [
          'logixa_math',
          'logixa_logger',
          'logixa_design_system',
          'logixa_db_sync',
          'logixa_router',
        ]) {
          expect(byName[name]!['status'], 'incompatible');
          expect(
            (byName[name]!['reasons']! as List<dynamic>).join(' '),
            contains('does not overlap'),
          );
        }
        expect(byName['logixa_state']!['status'], 'compatible');
        expect(byName['logixa_router']!['status'], 'incompatible');
      },
    );

    test('doctor human and JSON output agree on every verdict', () async {
      final human = await runCli([
        'doctor',
      ], pubspec: 'name: app\nenvironment:\n  sdk: ^3.13.0\n');
      final json = await runCli(
        ['doctor'],
        pubspec: 'name: app\nenvironment:\n  sdk: ^3.13.0\n',
        json: true,
      );
      final text = human.output.lines.join('\n');
      final payload = json.output.payloads.single as Map<String, Object?>;
      final compatibility = payload['compatibility']! as Map<String, dynamic>;
      final packages = compatibility['packages']! as List<dynamic>;
      final ok = packages
          .where((p) => (p as Map)['status'] == 'compatible')
          .length;
      final setup = packages
          .where((p) => (p as Map)['status'] == 'needsSetup')
          .length;
      final blocked = packages
          .where((p) => (p as Map)['status'] == 'incompatible')
          .length;
      expect(ok, compatibility['compatible']);
      expect(setup, compatibility['needsSetup']);
      expect(blocked, compatibility['incompatible']);
      expect(
        text,
        contains(
          'Compatibility: $ok compatible, $setup need setup, $blocked not '
          'applicable',
        ),
      );
      // Every package listed in JSON must appear with a matching label.
      for (final entry in packages) {
        final map = entry as Map<String, dynamic>;
        final name = map['package'] as String;
        final label = switch (map['status']) {
          'compatible' => 'OK     ',
          'needsSetup' => 'SETUP  ',
          _ => 'BLOCKED',
        };
        expect(text, contains('[$label] $name'));
      }
    });

    test('doctor accepts a local registry file via --registry', () async {
      final temp = await Directory.systemTemp.createTemp('logixa_reg_');
      addTearDown(() => temp.delete(recursive: true));
      final registryFile = File('${temp.path}/registry.json');
      final original = jsonDecode(
        File('registry.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final packages = original['packages']! as List<dynamic>;
      packages.removeRange(1, packages.length);
      registryFile.writeAsStringSync(jsonEncode(original));

      final result = await runCli(
        ['doctor'],
        flutter: null,
        pubspec: 'name: plain\nenvironment:\n  sdk: ^3.13.0\n',
        registryPath: registryFile.path,
        json: true,
      );
      expect(result.exitCode, ExitCodes.success);
      final payload = result.output.payloads.single as Map<String, Object?>;
      final compatibility = payload['compatibility']! as Map<String, dynamic>;
      expect(compatibility['total'], 1);
      expect(compatibility['packages'] as List<dynamic>, hasLength(1));
    });

    test(
      'doctor rejects an invalid registry file with a usage error',
      () async {
        final temp = await Directory.systemTemp.createTemp('logixa_reg_');
        addTearDown(() => temp.delete(recursive: true));
        final broken = File('${temp.path}/broken.json')
          ..writeAsStringSync(
            '{"schemaVersion": 1, "source": "x", "packages": []}',
          );

        final result = await runCli(
          ['doctor'],
          pubspec: 'name: plain\nenvironment:\n  sdk: ^3.13.0\n',
          registryPath: broken.path,
          json: true,
        );
        expect(result.exitCode, ExitCodes.usage);
        final payload = result.output.payloads.single as Map<String, Object?>;
        final error = payload['error']! as Map<String, dynamic>;
        expect(error['code'], 'usage');
        expect(error['message'] as String, contains('Invalid registry'));
      },
    );

    test('doctor reports a missing registry file as a usage error', () async {
      final result = await runCli(
        ['doctor'],
        pubspec: 'name: plain\nenvironment:\n  sdk: ^3.13.0\n',
        registryPath: '${Directory.systemTemp.path}/does_not_exist.json',
      );
      expect(result.exitCode, ExitCodes.usage);
      expect(
        result.output.errors.join(' '),
        contains('Registry file not found'),
      );
    });

    test('--registry without a path is a usage error', () async {
      final result = await runCli(['doctor', '--registry'], json: true);
      expect(result.exitCode, ExitCodes.usage);
      final payload = result.output.payloads.single as Map<String, Object?>;
      expect((payload['error']! as Map)['code'], 'usage');
      expect(
        (payload['error']! as Map)['message'] as String,
        contains('--registry'),
      );
    });

    test('doctor human output lists per-package verdicts', () async {
      final result = await runCli([
        'doctor',
      ], pubspec: 'name: plain\nenvironment:\n  sdk: ^3.13.0\n');
      final text = result.output.lines.join('\n');
      expect(text, contains('logixa_math'));
      expect(text, contains('logixa_design_system'));
      expect(text, contains('[BLOCKED]'));
    });
  });
}
