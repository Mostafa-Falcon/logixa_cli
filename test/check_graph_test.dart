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
      'graph reports zero cross-package coupling and project usage',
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
        expect(payload['crossPackageCoupling'], isFalse);
        final nodes = (payload['nodes']! as List<dynamic>)
            .cast<Map<String, Object?>>();
        final mathNode = nodes.firstWhere((n) => n['package'] == 'logixa_math');
        expect(mathNode['usedInProject'], isTrue);
        expect(mathNode['dependsOnLogixa'], isEmpty);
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
      expect(output, contains('cross-package coupling: none'));
      expect(output, contains('logixa_logger'));
      expect(output, contains('[USED]'));
    });
  });
}
