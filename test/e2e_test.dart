import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// End-to-end tests that execute the real CLI entry point in a subprocess.
///
/// These guard the pieces in-process tests cannot: the `bin/logixa.dart`
/// wiring, process exit codes, and stdout/stderr separation.
void main() {
  // `dart test` compiles tests to a temp isolate, so Platform.script is not
  // the test file. The package root is the process working directory.
  final packageRoot = Directory.current.path;
  final bin = File('$packageRoot/bin/logixa.dart');

  Future<ProcessResult> run(List<String> arguments, {String? cwd}) {
    return Process.run(
      Platform.resolvedExecutable,
      ['run', bin.path, ...arguments],
      workingDirectory: cwd ?? packageRoot,
      runInShell: Platform.isWindows,
    );
  }

  test('--version exits 0 with a version line', () async {
    final result = await run(['--version']);
    expect(result.exitCode, 0);
    expect('${result.stdout}', matches(RegExp(r'logixa \d+\.\d+\.\d+')));
  });

  test('--json list emits parseable JSON to stdout only', () async {
    final result = await run(['list', '--json']);
    expect(result.exitCode, 0);
    final decoded = jsonDecode('${result.stdout}') as Map<String, dynamic>;
    expect(decoded['command'], 'list');
    expect(decoded['packages'] as List<dynamic>, hasLength(6));
    expect('${result.stderr}', isEmpty);
  });

  test('an unknown command exits 64 and explains on stderr', () async {
    final result = await run(['frobnicate']);
    expect(result.exitCode, 64);
    expect('${result.stderr}', contains('Unknown command'));
  });

  test('doctor works in a Dart project that uses no Logixa library', () async {
    final temp = await Directory.systemTemp.createTemp('logixa_e2e_');
    addTearDown(() => temp.delete(recursive: true));
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: plain_dart
environment:
  sdk: ^3.13.0
''');
    final result = await run(['doctor', '--json'], cwd: temp.path);
    expect(result.exitCode, 0);
    final decoded = jsonDecode('${result.stdout}') as Map<String, dynamic>;
    expect(decoded['ok'], isTrue);
    final project = decoded['project'] as Map<String, dynamic>;
    expect(project['kind'], 'dartPackage');
    expect(project['dependencies'], isEmpty);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'create project writes a runnable Flutter starter and reports JSON',
    () async {
      final temp = await Directory.systemTemp.createTemp('logixa_e2e_create_');
      addTearDown(() => temp.delete(recursive: true));
      final result = await run([
        'create',
        'project',
        'e2e_app',
        '--router',
        '--json',
      ], cwd: temp.path);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final decoded = jsonDecode('${result.stdout}') as Map<String, dynamic>;
      expect(decoded['ok'], isTrue);
      expect(decoded['name'], 'e2e_app');
      expect(decoded['kind'], 'flutterApp');
      expect(
        decoded['packages'] as List<dynamic>,
        containsAll(<dynamic>['logixa_state', 'logixa_router']),
      );
      final root = '${temp.path}/e2e_app';
      for (final path in [
        'pubspec.yaml',
        'lib/main.dart',
        'lib/home_page.dart',
        'lib/i18n.dart',
        'test/app_test.dart',
      ]) {
        expect(File('$root/$path').existsSync(), isTrue, reason: path);
      }
      expect('${result.stderr}', isEmpty);

      // A second run against the same name is refused with the project code.
      final again = await run(['create', 'project', 'e2e_app'], cwd: temp.path);
      expect(again.exitCode, 78);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('init adds Logixa scaffolding to an existing project', () async {
    final temp = await Directory.systemTemp.createTemp('logixa_e2e_init_');
    addTearDown(() => temp.delete(recursive: true));
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: existing_cli
environment:
  sdk: ^3.13.0
''');
    File('${temp.path}/README.md').writeAsStringSync('keep me');
    final result = await run(['init', '--logger'], cwd: temp.path);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(File('${temp.path}/README.md').readAsStringSync(), 'keep me');
    expect(File('${temp.path}/lib/main.dart').existsSync(), isTrue);
    final pubspec = File('${temp.path}/pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('logixa_state: any'));
    expect(pubspec, contains('logixa_logger: any'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('add writes feature files in a subprocess and reports JSON', () async {
    final temp = await Directory.systemTemp.createTemp('logixa_e2e_add_');
    addTearDown(() => temp.delete(recursive: true));
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: e2e_shop
environment:
  sdk: ^3.13.0
''');
    final result = await run([
      'add',
      'service',
      'api_client',
      '--json',
    ], cwd: temp.path);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final decoded = jsonDecode('${result.stdout}') as Map<String, dynamic>;
    expect(decoded['ok'], isTrue);
    expect(decoded['kind'], 'service');
    expect(decoded['files'], <dynamic>['lib/services/api_client_service.dart']);
    final service = File('${temp.path}/lib/services/api_client_service.dart')
        .readAsStringSync();
    expect(service, contains('class ApiClientService'));
    expect('${result.stderr}', isEmpty);

    // A second run refuses to overwrite the existing file with exit 78.
    final again = await run(['add', 'service', 'api_client'], cwd: temp.path);
    expect(again.exitCode, 78);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('generate writes a model in a subprocess and reports JSON', () async {
    final temp = await Directory.systemTemp.createTemp('logixa_e2e_gen_');
    addTearDown(() => temp.delete(recursive: true));
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: e2e_models
environment:
  sdk: ^3.13.0
''');
    final result = await run([
      'generate',
      'model',
      'order_item',
      '--json',
    ], cwd: temp.path);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final decoded = jsonDecode('${result.stdout}') as Map<String, dynamic>;
    expect(decoded['ok'], isTrue);
    expect(decoded['kind'], 'model');
    expect(decoded['files'], <dynamic>['lib/models/order_item.dart']);
    final model = File('${temp.path}/lib/models/order_item.dart')
        .readAsStringSync();
    expect(model, contains('class OrderItem'));
    expect('${result.stderr}', isEmpty);

    // A second run refuses to overwrite the existing file with exit 78.
    final again = await run([
      'generate',
      'model',
      'order_item',
    ], cwd: temp.path);
    expect(again.exitCode, 78);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'upgrade --offline reports dependencies without touching the network',
    () async {
      final temp = await Directory.systemTemp.createTemp('logixa_e2e_upgrade_');
      addTearDown(() => temp.delete(recursive: true));
      File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: e2e_upgrade
environment:
  sdk: ^3.13.0
dependencies:
  logixa_state: ^1.4.0
''');
      final result = await run([
        'upgrade',
        '--offline',
        '--json',
      ], cwd: temp.path);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final decoded = jsonDecode('${result.stdout}') as Map<String, dynamic>;
      expect(decoded['ok'], isTrue);
      expect(decoded['dryRun'], isTrue);
      final entries = decoded['entries']! as List<dynamic>;
      expect(entries, hasLength(1));
      expect((entries.first as Map<String, dynamic>)['status'], 'offline');
      expect('${result.stderr}', isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
