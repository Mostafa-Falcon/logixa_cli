import 'dart:io';

import 'package:logixa_cli/logixa_cli.dart';
import 'package:test/test.dart';

import 'command_test.dart';

void main() {
  group('check & graph commands', () {
    test(
      'check passes when declared Logixa packages fit the project',
      () async {
        final result = await runCli(
          ['check'],
          pubspec: '''
name: sample_app
environment:
  sdk: ^3.13.0
  flutter: ">=3.47.0"
dependencies:
  flutter:
    sdk: flutter
  logixa_state: ^1.3.1
  logixa_router: ^0.2.0
''',
          json: true,
        );

        expect(result.exitCode, ExitCodes.success);
        final payload = result.output.payloads.single as Map<String, Object?>;
        expect(payload['command'], 'check');
        expect(payload['ok'], isTrue);
        expect(payload['blockers'], isEmpty);
        expect(payload['declared']! as List<dynamic>, hasLength(2));
      },
    );

    test(
      'check fails with project exit code when declared package is blocked',
      () async {
        final result = await runCli(
          ['check'],
          flutter: null,
          pubspec: '''
name: pure_dart_cli
environment:
  sdk: ^3.13.0
dependencies:
  logixa_design_system: ^1.4.0
''',
          json: true,
        );

        expect(result.exitCode, ExitCodes.project);
        final payload = result.output.payloads.single as Map<String, Object?>;
        expect(payload['ok'], isFalse);
        expect(payload['blockers']! as List<dynamic>, isNotEmpty);
      },
    );

    test('check fails cleanly when pubspec.yaml is missing', () async {
      final result = await runCli(['check']);
      expect(result.exitCode, ExitCodes.project);
    });

    test(
      'graph reports catalog mode when sibling checkouts are absent',
      () async {
        final result = await runCli(
          ['graph'],
          pubspec: '''
name: sample_app
environment:
  sdk: ^3.13.0
dependencies:
  logixa_math: ^1.4.0
''',
          json: true,
        );

        expect(result.exitCode, ExitCodes.success);
        final payload = result.output.payloads.single as Map<String, Object?>;
        expect(payload['command'], 'graph');
        expect(payload['analysisMode'], 'catalog');
        expect(payload['crossPackageCoupling'], isNull);
        final nodes = (payload['nodes']! as List<dynamic>)
            .cast<Map<String, Object?>>();
        final mathNode = nodes.firstWhere((n) => n['package'] == 'logixa_math');
        expect(mathNode['usedInProject'], isTrue);
        expect(mathNode['dependsOnLogixa'], isEmpty);
      },
    );

    test(
      'graph inspects sibling workspace manifests and detects coupling',
      () async {
        final root = await Directory.systemTemp.createTemp('logixa_ws_');
        addTearDown(() => root.delete(recursive: true));

        Directory('${root.path}/logixa_math').createSync();
        File('${root.path}/logixa_math/pubspec.yaml').writeAsStringSync('''
name: logixa_math
dependencies:
  meta: ^1.16.0
''');
        Directory('${root.path}/logixa_state').createSync();
        File('${root.path}/logixa_state/pubspec.yaml').writeAsStringSync('''
name: logixa_state
dependencies:
  logixa_logger: ^1.2.2
''');

        final output = BufferOutputSink();
        final cli = LogixaCli(
          environmentProbe: EnvironmentProbe(
            runner: FakeRunner(),
            workingDirectoryOverride: Directory('${root.path}/logixa_math'),
          ),
          outputFactory: (_) => output,
        );

        final exitCode = await cli.run(['graph', '--json']);
        expect(exitCode, ExitCodes.success);
        final payload = output.payloads.single as Map<String, Object?>;
        expect(payload['analysisMode'], 'workspace');
        expect(payload['crossPackageCoupling'], isTrue);

        final nodes = (payload['nodes']! as List<dynamic>)
            .cast<Map<String, Object?>>();
        final stateNode = nodes.firstWhere(
          (n) => n['package'] == 'logixa_state',
        );
        expect(stateNode['dependsOnLogixa'], ['logixa_logger']);
      },
    );

    test('graph renders readable text summary without --json', () async {
      final result = await runCli(
        ['graph'],
        pubspec: '''
name: sample_app
environment:
  sdk: ^3.13.0
dependencies:
  logixa_logger: ^1.2.1
''',
      );

      expect(result.exitCode, ExitCodes.success);
      final output = result.output.lines.join('\n');
      expect(output, contains('registry catalog'));
      expect(output, contains('logixa_logger'));
      expect(output, contains('[USED]'));
    });

    test(
      'graph discovers the workspace root from a deeply nested directory',
      () async {
        final root = await Directory.systemTemp.createTemp('logixa_ws_deep_');
        addTearDown(() => root.delete(recursive: true));

        Directory('${root.path}/logixa_math/lib/src')
            .createSync(recursive: true);
        File('${root.path}/logixa_math/pubspec.yaml').writeAsStringSync('''
name: logixa_math
dependencies:
  meta: ^1.16.0
''');
        Directory('${root.path}/logixa_state').createSync();
        File('${root.path}/logixa_state/pubspec.yaml').writeAsStringSync('''
name: logixa_state
dependencies:
  logixa_logger: ^1.2.2
''');

        final output = BufferOutputSink();
        final cli = LogixaCli(
          environmentProbe: EnvironmentProbe(
            runner: FakeRunner(),
            workingDirectoryOverride: Directory(
              '${root.path}/logixa_math/lib/src',
            ),
          ),
          outputFactory: (_) => output,
        );

        final exitCode = await cli.run(['graph', '--json']);
        expect(exitCode, ExitCodes.success);
        final payload = output.payloads.single as Map<String, Object?>;
        expect(payload['analysisMode'], 'workspace');
        expect(payload['analysisComplete'], isTrue);
        expect(payload['workspaceRoot'], root.path);
        expect(payload['crossPackageCoupling'], isTrue);
      },
    );

    test(
      'graph reports incomplete analysis when a sibling manifest is malformed',
      () async {
        final root = await Directory.systemTemp.createTemp('logixa_ws_bad_');
        addTearDown(() => root.delete(recursive: true));

        Directory('${root.path}/logixa_math').createSync();
        File('${root.path}/logixa_math/pubspec.yaml').writeAsStringSync('''
name: logixa_math
dependencies:
  meta: ^1.16.0
''');
        Directory('${root.path}/logixa_state').createSync();
        // Invalid YAML: an unclosed flow mapping.
        File('${root.path}/logixa_state/pubspec.yaml').writeAsStringSync(
          'name: logixa_state\ndependencies: { logixa_logger: ^1.2.2',
        );

        final output = BufferOutputSink();
        final cli = LogixaCli(
          environmentProbe: EnvironmentProbe(
            runner: FakeRunner(),
            workingDirectoryOverride: Directory('${root.path}/logixa_math'),
          ),
          outputFactory: (_) => output,
        );

        final exitCode = await cli.run(['graph', '--json']);
        expect(exitCode, ExitCodes.failure);
        final payload = output.payloads.single as Map<String, Object?>;
        expect(payload['analysisMode'], 'workspaceIncomplete');
        expect(payload['analysisComplete'], isFalse);
        expect(payload['ok'], isFalse);
        // Coupling cannot be claimed when a manifest failed to parse.
        expect(payload['crossPackageCoupling'], isNull);
        final errors = (payload['analysisErrors']! as List<dynamic>)
            .cast<Map<String, Object?>>();
        expect(errors.single['package'], 'logixa_state');
        expect(errors.single['message'], isNotEmpty);
      },
    );

    test(
      'graph human output never claims zero coupling on incomplete analysis',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'logixa_ws_bad_txt_',
        );
        addTearDown(() => root.delete(recursive: true));

        Directory('${root.path}/logixa_math').createSync();
        File('${root.path}/logixa_math/pubspec.yaml').writeAsStringSync('''
name: logixa_math
dependencies:
  meta: ^1.16.0
''');
        Directory('${root.path}/logixa_state').createSync();
        // Valid YAML, but `dependencies` is not a mapping.
        File('${root.path}/logixa_state/pubspec.yaml')
            .writeAsStringSync('name: logixa_state\ndependencies: not-a-map\n');

        final output = BufferOutputSink();
        final cli = LogixaCli(
          environmentProbe: EnvironmentProbe(
            runner: FakeRunner(),
            workingDirectoryOverride: Directory('${root.path}/logixa_math'),
          ),
          outputFactory: (_) => output,
        );

        final exitCode = await cli.run(['graph']);
        expect(exitCode, ExitCodes.failure);
        final text = output.lines.join('\n');
        expect(text, contains('INCOMPLETE ANALYSIS'));
        expect(text, isNot(contains('zero cross-package coupling verified')));
        expect(text, contains('logixa_state'));
      },
    );
  });
}
