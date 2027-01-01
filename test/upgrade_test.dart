import 'dart:io';

import 'package:logixa_cli/logixa_cli.dart';
import 'package:test/test.dart';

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

Future<Directory> _project(String pubspec) async {
  final dir = await Directory.systemTemp.createTemp('logixa_upgrade_');
  addTearDown(() => dir.delete(recursive: true));
  File('${dir.path}/pubspec.yaml').writeAsStringSync(pubspec);
  return dir;
}

const String _sample = '''
name: shop_app
environment:
  sdk: ^3.13.0
dependencies:
  flutter:
    sdk: flutter
  logixa_state: ^1.4.0
  logixa_logger: ^1.2.2
''';

void main() {
  group('upgrade command', () {
    test('--offline reports every Logixa dependency as offline', () async {
      final dir = await _project(_sample);
      final result = await _runIn(dir, ['upgrade', '--offline'], json: true);
      expect(result.exitCode, ExitCodes.success);
      final payload = result.output.payloads.single as Map<String, Object?>;
      expect(payload['dryRun'], isTrue);
      expect(payload['applied'], isFalse);
      final entries = payload['entries']! as List<Object?>;
      expect(entries, hasLength(2));
      final state = entries.first! as Map<String, Object?>;
      expect(state['package'], 'logixa_state');
      expect(state['declared'], '^1.4.0');
      expect(state['status'], 'offline');
      expect(state['latest'], isNull);
    });

    test('--offline --apply never rewrites the pubspec', () async {
      final dir = await _project(_sample);
      final result = await _runIn(dir, [
        'upgrade',
        '--offline',
        '--apply',
      ], json: true);
      expect(result.exitCode, ExitCodes.success);
      expect(File('${dir.path}/pubspec.yaml').readAsStringSync(), _sample);
    });

    test('reports a project without Logixa dependencies', () async {
      final dir = await _project('''
name: plain
environment:
  sdk: ^3.13.0
dependencies:
  collection: ^1.18.0
''');
      final result = await _runIn(dir, ['upgrade', '--offline'], json: true);
      expect(result.exitCode, ExitCodes.success);
      final payload = result.output.payloads.single as Map<String, Object?>;
      expect(payload['entries'], isEmpty);
      final human = await _runIn(dir, ['upgrade', '--offline']);
      expect(human.exitCode, ExitCodes.success);
      expect(human.output.lines.join('\n'), contains('No Logixa dependencies'));
    });

    test('requires a pubspec.yaml', () async {
      final dir = await Directory.systemTemp.createTemp('logixa_upgrade_');
      addTearDown(() => dir.delete(recursive: true));
      final result = await _runIn(dir, ['upgrade', '--offline']);
      expect(result.exitCode, ExitCodes.project);
    });

    test('rejects positional arguments and unknown flags', () async {
      final dir = await _project(_sample);
      expect(
        (await _runIn(dir, ['upgrade', 'extra'])).exitCode,
        ExitCodes.usage,
      );
      expect(
        (await _runIn(dir, ['upgrade', '--bogus'])).exitCode,
        ExitCodes.usage,
      );
    });

    test('--help prints usage and options', () async {
      final dir = await _project(_sample);
      final result = await _runIn(dir, ['upgrade', '--help']);
      expect(result.exitCode, ExitCodes.success);
      expect(result.output.lines.join('\n'), contains('--apply'));
    });
  });

  group('classifyConstraint', () {
    test('caret constraints', () {
      // ^1.4.0 means >=1.4.0 <2.0.0, so 1.5.0 is still allowed.
      expect(classifyConstraint('^1.4.0', '1.5.0'), 'up-to-date');
      expect(classifyConstraint('^1.4.0', '2.0.0'), 'outdated');
      expect(classifyConstraint('^1.4.0', '1.4.9'), 'up-to-date');
      expect(classifyConstraint('^1.5.0', '1.5.0'), 'up-to-date');
      expect(classifyConstraint('^2.0.0', '1.5.0'), 'ahead');
      expect(classifyConstraint('^0.4.0', '0.4.3'), 'up-to-date');
      expect(classifyConstraint('^0.4.0', '0.5.0'), 'outdated');
      expect(classifyConstraint('^0.0.3', '0.0.4'), 'outdated');
    });

    test('any, ranges and exact pins', () {
      expect(classifyConstraint('any', '9.9.9'), 'up-to-date');
      expect(classifyConstraint('>=1.0.0 <2.0.0', '1.9.0'), 'up-to-date');
      expect(classifyConstraint('>=1.0.0 <2.0.0', '2.0.0'), 'outdated');
      expect(classifyConstraint('>=1.0.0', '2.0.0'), 'up-to-date');
      expect(classifyConstraint('1.4.0', '1.5.0'), 'outdated');
      expect(classifyConstraint('1.5.0', '1.5.0'), 'ahead');
      expect(classifyConstraint('not-a-version', '1.0.0'), 'unresolved');
    });
  });

  group('rewriteLogixaConstraint', () {
    test('replaces only the target constraint and keeps comments', () {
      const pubspec = '''
name: app
dependencies:
  flutter:
    sdk: flutter
  logixa_state: ^1.4.0 # pinned for now
  logixa_logger: ^1.2.2
''';
      final updated = rewriteLogixaConstraint(
        pubspec,
        package: 'logixa_state',
        version: '^1.5.0',
      );
      expect(updated, contains('  logixa_state: ^1.5.0 # pinned for now'));
      expect(updated, contains('  logixa_logger: ^1.2.2'));
      expect(updated, contains('  flutter:\n    sdk: flutter'));
    });

    test('leaves path, git and inline-map entries untouched', () {
      const pubspec = '''
name: app
dependencies:
  logixa_state:
    path: ../logixa_state
  logixa_math: {path: ../logixa_math}
''';
      expect(
        rewriteLogixaConstraint(
          pubspec,
          package: 'logixa_state',
          version: '^1.5.0',
        ),
        pubspec,
      );
      expect(
        rewriteLogixaConstraint(
          pubspec,
          package: 'logixa_math',
          version: '^1.5.0',
        ),
        pubspec,
      );
    });

    test('does not touch packages outside the dependencies block', () {
      const pubspec = '''
name: app
dependencies:
  logixa_state: ^1.4.0
dev_dependencies:
  logixa_state: ^1.0.0
''';
      final updated = rewriteLogixaConstraint(
        pubspec,
        package: 'logixa_state',
        version: '^1.5.0',
      );
      expect(updated, contains('dependencies:\n  logixa_state: ^1.5.0'));
      expect(updated, contains('dev_dependencies:\n  logixa_state: ^1.0.0'));
    });
  });
}
