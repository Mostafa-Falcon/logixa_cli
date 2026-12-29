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
    expect(decoded['packages'] as List<dynamic>, hasLength(5));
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
}
