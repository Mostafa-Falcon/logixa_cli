import 'dart:convert';
import 'dart:io';

import 'package:logixa_cli/logixa_cli.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// Runs the CLI in-process against [directory] (not a fresh temp dir).
Future<({int exitCode, BufferOutputSink output})> _runIn(
  Directory directory,
  List<String> arguments, {
  bool json = false,
}) async {
  final output = BufferOutputSink();
  final cli = LogixaCli(
    environmentProbe: EnvironmentProbe(
      runner: _NoopRunner(),
      workingDirectoryOverride: directory,
    ),
    outputFactory: (_) => output,
  );
  final exitCode = await cli.run([...arguments, if (json) '--json']);
  return (exitCode: exitCode, output: output);
}

class _NoopRunner implements ProcessRunner {
  @override
  Future<ProcessResultData> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async => const ProcessResultData(exitCode: 0, stdout: '', stderr: '');
}

Future<Directory> _tempDir() async {
  final dir = await Directory.systemTemp.createTemp('logixa_scaffold_');
  addTearDown(() => dir.delete(recursive: true));
  return dir;
}

void main() {
  group('create project', () {
    test('writes a Flutter app with state only by default', () async {
      final temp = await _tempDir();
      final result = await _runIn(temp, ['create', 'project', 'todo_app']);
      expect(result.exitCode, ExitCodes.success);

      final root = '${temp.path}/todo_app';
      for (final path in [
        'pubspec.yaml',
        'README.md',
        '.gitignore',
        'analysis_options.yaml',
        'lib/main.dart',
        'lib/i18n.dart',
        'lib/home_page.dart',
        'test/app_test.dart',
      ]) {
        expect(
          File('$root/$path').existsSync(),
          isTrue,
          reason: '$path should exist',
        );
      }
      expect(File('$root/lib/home_page.dart').existsSync(), isTrue);
      final pubspec =
          loadYaml(File('$root/pubspec.yaml').readAsStringSync()) as Map;
      expect(pubspec['name'], 'todo_app');
      final deps = pubspec['dependencies'] as Map;
      expect(deps.keys, contains('flutter'));
      expect(deps.keys, contains('logixa_state'));
      expect(deps.keys, isNot(contains('logixa_router')));
      final devDeps = pubspec['dev_dependencies'] as Map;
      expect(devDeps.keys, contains('flutter_test'));
      expect(devDeps.keys, contains('flutter_lints'));
      expect(pubspec['flutter'], isNotNull);

      final main = File('$root/lib/main.dart').readAsStringSync();
      expect(main, contains('class TodoAppApp extends StatelessWidget'));
      expect(main, contains('LxMaterialApp('));
      expect(main, contains('home: const HomePage()'));
      expect(main, isNot(contains('LxTheme.light()')));
    });

    test('wires every requested feature into the generated sources', () async {
      final temp = await _tempDir();
      final result = await _runIn(temp, [
        'create',
        'project',
        'shop',
        '--design-system',
        '--router',
        '--logger',
        '--description',
        'Shop demo',
      ]);
      expect(result.exitCode, ExitCodes.success);
      final root = '${temp.path}/shop';
      final pubspec = File('$root/pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('logixa_state: any'));
      expect(pubspec, contains('logixa_design_system: any'));
      expect(pubspec, contains('logixa_router: any'));
      expect(pubspec, contains('logixa_logger: any'));
      expect(pubspec, isNot(contains('logixa_math')));
      expect(pubspec, contains('Shop demo'));

      final main = File('$root/lib/main.dart').readAsStringSync();
      expect(main, contains('LxTheme.build(LxTokens.fallback)'));
      expect(main, contains('darkTheme: _darkTheme'));
      expect(main, contains('final Map<String, WidgetBuilder> _routes'));
      expect(main, contains('LogPipeline('));
      expect(main, contains('LxCallbackStateObserver'));
      expect(main, contains('routes: _routes'));
    });

    test('builds a pure Dart package with math and router demos', () async {
      final temp = await _tempDir();
      final result = await _runIn(temp, [
        'create',
        'project',
        'calc',
        '--kind',
        'dart',
        '--math',
        '--router',
        '--logger',
        '--features',
        'state,math,router,logger',
      ]);
      expect(result.exitCode, ExitCodes.success);
      final root = '${temp.path}/calc';
      expect(File('$root/lib/home_page.dart').existsSync(), isFalse);
      expect(File('$root/lib/i18n.dart').existsSync(), isFalse);
      final pubspec =
          loadYaml(File('$root/pubspec.yaml').readAsStringSync()) as Map;
      expect(pubspec['name'], 'calc');
      final deps = pubspec['dependencies'] as Map;
      expect(deps.keys, isNot(contains('flutter')));
      expect(deps.keys, containsAll(<String>['logixa_math', 'logixa_router']));
      expect(pubspec['environment'] as Map, isNot(contains('flutter')));
      final devDeps = pubspec['dev_dependencies'] as Map;
      expect(devDeps.keys, contains('test'));
      expect(devDeps.keys, isNot(contains('flutter_lints')));
      expect(pubspec.containsKey('flutter'), isFalse);

      final main = File('$root/lib/main.dart').readAsStringSync();
      expect(main, contains("import 'package:logixa_state/core.dart';"));
      expect(main, contains('Numbers.roundTo'));
      expect(main, contains('LxRouter('));
      expect(main, contains('void main() async'));
      final analysis = File('$root/analysis_options.yaml').readAsStringSync();
      expect(analysis, isNot(contains('flutter_lints')));
    });

    test(
      '--features none produces a starter without Logixa packages',
      () async {
        final temp = await _tempDir();
        final result = await _runIn(temp, [
          'create',
          'project',
          'bare',
          '--features',
          'none',
          '--no-tests',
          '--no-analysis',
        ]);
        expect(result.exitCode, ExitCodes.success);
        final root = '${temp.path}/bare';
        final pubspec = File('$root/pubspec.yaml').readAsStringSync();
        expect(pubspec, isNot(contains('logixa_')));
        expect(File('$root/test/app_test.dart').existsSync(), isFalse);
        expect(File('$root/analysis_options.yaml').existsSync(), isFalse);
        final main = File('$root/lib/main.dart').readAsStringSync();
        expect(main, contains('LxMaterialApp('));
      },
    );

    test('--dry-run reports the plan without writing anything', () async {
      final temp = await _tempDir();
      final result = await _runIn(temp, [
        'create',
        'project',
        'plan_only',
        '--dry-run',
      ], json: true);
      expect(result.exitCode, ExitCodes.success);
      expect(Directory('${temp.path}/plan_only').existsSync(), isFalse);
      final payload = result.output.payloads.single as Map<String, Object?>;
      expect(payload['dryRun'], isTrue);
      expect(payload['ok'], isTrue);
      expect(payload['packages'], <String>['logixa_state']);
      final plan = payload['plan']! as Map<String, Object?>;
      expect(
        plan['files'],
        containsAll(<String>[
          'pubspec.yaml',
          'lib/main.dart',
          'lib/home_page.dart',
          'test/app_test.dart',
        ]),
      );
    });

    test('JSON output lists written files after an apply', () async {
      final temp = await _tempDir();
      final result = await _runIn(temp, [
        'create',
        'project',
        'json_app',
        '--apply',
      ], json: true);
      expect(result.exitCode, ExitCodes.success);
      final payload = result.output.payloads.single as Map<String, Object?>;
      expect(payload['dryRun'], isFalse);
      expect(payload['kind'], 'flutterApp');
      expect(payload['root'], resolveProjectRoot(temp.path, 'json_app'));
      expect(
        payload['written'],
        containsAll(<String>['pubspec.yaml', 'lib/main.dart']),
      );
      expect(payload['skipped'], isEmpty);
      expect(jsonEncode(payload), isNotEmpty);
    });

    test('refuses to overwrite a non-empty target directory', () async {
      final temp = await _tempDir();
      final existing = Directory('${temp.path}/taken')..createSync();
      File('${existing.path}/keep.txt').writeAsStringSync('user data');
      final result = await _runIn(temp, ['create', 'project', 'taken']);
      expect(result.exitCode, ExitCodes.project);
      expect(File('${existing.path}/keep.txt').existsSync(), isTrue);
      expect(File('${existing.path}/pubspec.yaml').existsSync(), isFalse);
    });

    test('rejects invalid project names with a usage error', () async {
      final temp = await _tempDir();
      for (final name in ['Bad-Name', 'class', '1abc']) {
        final result = await _runIn(temp, ['create', 'project', name]);
        expect(result.exitCode, ExitCodes.usage, reason: name);
        expect(Directory('${temp.path}/$name').existsSync(), isFalse);
      }
    });

    test('rejects unknown targets, flags and feature names', () async {
      final temp = await _tempDir();
      final wrongTarget = await _runIn(temp, ['create', 'app', 'x']);
      expect(wrongTarget.exitCode, ExitCodes.usage);
      final unknownFlag = await _runIn(temp, [
        'create',
        'project',
        'x',
        '--bogus',
      ]);
      expect(unknownFlag.exitCode, ExitCodes.usage);
      final badFeature = await _runIn(temp, [
        'create',
        'project',
        'x',
        '--features',
        'state,nope',
      ]);
      expect(badFeature.exitCode, ExitCodes.usage);
      final badKind = await _runIn(temp, [
        'create',
        'project',
        'x',
        '--kind',
        'web',
      ]);
      expect(badKind.exitCode, ExitCodes.usage);
      final both = await _runIn(temp, [
        'create',
        'project',
        'x',
        '--dry-run',
        '--apply',
      ]);
      expect(both.exitCode, ExitCodes.usage);
      final missing = await _runIn(temp, ['create', 'project']);
      expect(missing.exitCode, ExitCodes.usage);
    });

    test('--help prints the option list and exits 0', () async {
      final temp = await _tempDir();
      final result = await _runIn(temp, ['create', '--help']);
      expect(result.exitCode, ExitCodes.success);
      final help = result.output.lines.join('\n');
      expect(help, contains('logixa create project <name>'));
      expect(help, contains('--design-system'));
      expect(help, contains('--dry-run'));
    });
  });

  group('init', () {
    test(
      'adds scaffolding and dependencies to an existing Dart project',
      () async {
        final temp = await _tempDir();
        File('${temp.path}/pubspec.yaml').writeAsStringSync('''
# Existing project
name: legacy_tool
description: Keeps working
environment:
  sdk: ^3.13.0

dependencies:
  collection: ^1.19.0

dev_dependencies:
  lints: ^6.0.0
''');
        File('${temp.path}/README.md').writeAsStringSync('# My own readme\n');
        final result = await _runIn(temp, ['init', '--math', '--logger']);
        expect(result.exitCode, ExitCodes.success);

        // Existing files are never overwritten.
        expect(
          File('${temp.path}/README.md').readAsStringSync(),
          '# My own readme\n',
        );
        expect(File('${temp.path}/lib/main.dart').existsSync(), isTrue);
        expect(File('${temp.path}/lib/home_page.dart').existsSync(), isFalse);
        expect(File('${temp.path}/test/app_test.dart').existsSync(), isTrue);

        final text = File('${temp.path}/pubspec.yaml').readAsStringSync();
        expect(text, contains('# Existing project'));
        final pubspec = loadYaml(text) as Map;
        final deps = pubspec['dependencies'] as Map;
        expect(deps.keys, containsAll(<String>['collection', 'logixa_state']));
        expect(deps.keys, contains('logixa_math'));
        expect(deps.keys, contains('logixa_logger'));
        expect(deps.keys, isNot(contains('logixa_router')));
        expect(deps['collection'], '^1.19.0');
      },
    );

    test('is idempotent: a second run changes nothing', () async {
      final temp = await _tempDir();
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: legacy_tool
environment:
  sdk: ^3.13.0
''');
      final first = await _runIn(temp, ['init', '--logger']);
      expect(first.exitCode, ExitCodes.success);
      final afterFirst = File('${temp.path}/pubspec.yaml').readAsStringSync();
      final mainAfterFirst = File('${temp.path}/lib/main.dart')
          .readAsStringSync();

      final second = await _runIn(temp, ['init', '--logger'], json: true);
      expect(second.exitCode, ExitCodes.success);
      final payload = second.output.payloads.single as Map<String, Object?>;
      expect(payload['written'], isEmpty);
      expect(payload['skipped'], contains('lib/main.dart'));
      final pubspec = payload['pubspec']! as Map<String, Object?>;
      expect(pubspec['changed'], isFalse);
      expect(File('${temp.path}/pubspec.yaml').readAsStringSync(), afterFirst);
      expect(
        File('${temp.path}/lib/main.dart').readAsStringSync(),
        mainAfterFirst,
      );
    });

    test('requires an existing pubspec.yaml', () async {
      final temp = await _tempDir();
      final result = await _runIn(temp, ['init']);
      expect(result.exitCode, ExitCodes.project);
      expect(File('${temp.path}/lib/main.dart').existsSync(), isFalse);
    });

    test('detects Flutter projects from environment.flutter', () async {
      final temp = await _tempDir();
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: legacy_app
environment:
  sdk: ^3.13.0
  flutter: ">=3.24.0"
''');
      final result = await _runIn(temp, [
        'init',
        '--design-system',
        '--router',
      ], json: true);
      expect(result.exitCode, ExitCodes.success);
      final payload = result.output.payloads.single as Map<String, Object?>;
      expect(payload['kind'], 'flutterApp');
      expect(File('${temp.path}/lib/home_page.dart').existsSync(), isTrue);
      final pubspec = File('${temp.path}/pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('logixa_design_system: any'));
      expect(pubspec, contains('logixa_router: any'));
    });

    test(
      'skips Flutter-only features for Dart projects with a warning',
      () async {
        final temp = await _tempDir();
        File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: pure_dart
environment:
  sdk: ^3.13.0
''');
        final result = await _runIn(temp, ['init', '--design-system']);
        expect(result.exitCode, ExitCodes.success);
        expect(
          result.output.errors.join('\n'),
          contains('logixa_design_system'),
        );
        expect(
          File('${temp.path}/pubspec.yaml').readAsStringSync(),
          isNot(contains('logixa_design_system')),
        );
      },
    );

    test('rejects positional arguments and --dry-run', () async {
      final temp = await _tempDir();
      File('${temp.path}/pubspec.yaml').writeAsStringSync('name: x\n');
      expect((await _runIn(temp, ['init', 'extra'])).exitCode, ExitCodes.usage);
      expect(
        (await _runIn(temp, ['init', '--dry-run'])).exitCode,
        ExitCodes.usage,
      );
    });
  });

  group('updatePubspecDependencies', () {
    test('inserts a dependencies block when missing', () {
      final update = updatePubspecDependencies(
        'name: demo\nenvironment:\n  sdk: ^3.13.0\n\ndev_dependencies:\n  test: ^1.34.0\n',
        isFlutter: false,
        packages: const ['logixa_state'],
      );
      expect(update.changed, isTrue);
      expect(update.added, const ['logixa_state']);
      final pubspec = loadYaml(update.content) as Map;
      expect((pubspec['dependencies'] as Map).keys, contains('logixa_state'));
      expect((pubspec['dev_dependencies'] as Map).keys, contains('test'));
    });

    test('appends to an existing dependencies block', () {
      final update = updatePubspecDependencies(
        'name: demo\ndependencies:\n  path: ^1.9.0\n\nflutter:\n  uses-material-design: true\n',
        isFlutter: true,
        packages: const ['logixa_state', 'logixa_router'],
      );
      expect(update.added, const ['logixa_state', 'logixa_router']);
      final pubspec = loadYaml(update.content) as Map;
      final deps = pubspec['dependencies'] as Map;
      expect(
        deps.keys,
        containsAll(<String>['path', 'logixa_state', 'logixa_router']),
      );
      expect(pubspec['flutter'], isNotNull);
    });

    test('reports no change when every package is already declared', () {
      const original = 'name: demo\ndependencies:\n  logixa_state: any\n';
      final update = updatePubspecDependencies(
        original,
        isFlutter: false,
        packages: const ['logixa_state'],
      );
      expect(update.changed, isFalse);
      expect(update.added, isEmpty);
      expect(update.content, original);
    });
  });
}
