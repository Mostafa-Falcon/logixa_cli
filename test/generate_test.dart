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

/// Creates a temp Flutter project with a `pubspec.yaml` and a `lib/` dir.
Future<Directory> _flutterProject({String? pubspec}) async {
  final dir = await Directory.systemTemp.createTemp('logixa_gen_');
  addTearDown(() => dir.delete(recursive: true));
  File('${dir.path}/pubspec.yaml').writeAsStringSync(
    pubspec ??
        '''
name: shop_app
environment:
  sdk: ^3.13.0
  flutter: ">=3.47.0"
dependencies:
  flutter:
    sdk: flutter
  logixa_state: ^1.5.0
''',
  );
  Directory('${dir.path}/lib').createSync();
  return dir;
}

void main() {
  group('generate model', () {
    test('writes an immutable model with JSON serialization', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, ['generate', 'model', 'order_item']);
      expect(result.exitCode, ExitCodes.success);
      final model = File('${dir.path}/lib/models/order_item.dart');
      expect(model.existsSync(), isTrue);
      final source = model.readAsStringSync();
      expect(source, contains('class OrderItem {'));
      expect(source, contains('factory OrderItem.fromJson('));
      expect(source, contains('Map<String, Object?> toJson()'));
      expect(source, contains('OrderItem copyWith('));
      expect(source, contains('operator =='));
      expect(source, contains('int get hashCode'));
      expect(source, contains("toString() => 'OrderItem(id: "));
    });

    test('works in a pure Dart project without adding dependencies', () async {
      final dir = await Directory.systemTemp.createTemp('logixa_gen_dart_');
      addTearDown(() => dir.delete(recursive: true));
      const pubspec = '''
name: tool_pkg
environment:
  sdk: ^3.13.0
''';
      File('${dir.path}/pubspec.yaml').writeAsStringSync(pubspec);
      final result = await _runIn(dir, ['generate', 'model', 'line']);
      expect(result.exitCode, ExitCodes.success);
      expect(File('${dir.path}/lib/models/line.dart').existsSync(), isTrue);
      expect(File('${dir.path}/pubspec.yaml').readAsStringSync(), pubspec);
    });
  });

  group('generate route', () {
    test('writes a typed LxRoute and adds logixa_router', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, ['generate', 'route', 'checkout']);
      expect(result.exitCode, ExitCodes.success);
      final route = File('${dir.path}/lib/routes/checkout_route.dart');
      expect(route.existsSync(), isTrue);
      final source = route.readAsStringSync();
      expect(
        source,
        contains("import 'package:logixa_router/logixa_router.dart';"),
      );
      expect(source, contains("const String checkoutRouteName = 'checkout';"));
      expect(source, contains("const String checkoutRoutePath = '/checkout';"));
      expect(source, contains('const LxRoute checkoutRoute = LxRoute('));
      expect(source, contains('name: checkoutRouteName'));
      final pubspec = File('${dir.path}/pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('logixa_router: any'));
      expect(pubspec, contains('logixa_state: ^1.5.0'));
    });

    test('--no-pubspec leaves pubspec.yaml untouched', () async {
      final dir = await _flutterProject();
      final before = File('${dir.path}/pubspec.yaml').readAsStringSync();
      final result = await _runIn(dir, [
        'generate',
        'route',
        'checkout',
        '--no-pubspec',
      ]);
      expect(result.exitCode, ExitCodes.success);
      expect(File('${dir.path}/pubspec.yaml').readAsStringSync(), before);
      expect(
        File('${dir.path}/lib/routes/checkout_route.dart').existsSync(),
        isTrue,
      );
    });

    test('is refused in a pure Dart project', () async {
      final dir = await Directory.systemTemp.createTemp('logixa_gen_dart_');
      addTearDown(() => dir.delete(recursive: true));
      File('${dir.path}/pubspec.yaml').writeAsStringSync('name: pure\n');
      final result = await _runIn(dir, ['generate', 'route', 'home']);
      expect(result.exitCode, ExitCodes.project);
    });
  });

  group('generate i18n', () {
    test('writes a locale translation map', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, ['generate', 'i18n', 'ar']);
      expect(result.exitCode, ExitCodes.success);
      final file = File('${dir.path}/lib/i18n/ar.dart');
      expect(file.existsSync(), isTrue);
      final source = file.readAsStringSync();
      expect(
        source,
        contains('const Map<String, LxTranslation> arTranslations ='),
      );
      expect(source, contains("'app.title': 'Ar app'"));
    });

    test('rejects invalid locale codes', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, ['generate', 'i18n', 'AR-1']);
      expect(result.exitCode, ExitCodes.usage);
    });
  });

  group('generate safety and output', () {
    test('refuses to overwrite an existing file', () async {
      final dir = await _flutterProject();
      final first = await _runIn(dir, ['generate', 'model', 'order']);
      expect(first.exitCode, ExitCodes.success);
      final path = '${dir.path}/lib/models/order.dart';
      File(path).writeAsStringSync('// custom');
      final second = await _runIn(dir, ['generate', 'model', 'order']);
      expect(second.exitCode, ExitCodes.project);
      expect(File(path).readAsStringSync(), '// custom');
    });

    test('--dry-run reports JSON without writing', () async {
      final dir = await _flutterProject();
      final before = File('${dir.path}/pubspec.yaml').readAsStringSync();
      final result = await _runIn(dir, [
        'generate',
        'route',
        'cart',
        '--dry-run',
      ], json: true);
      expect(result.exitCode, ExitCodes.success);
      final payload = result.output.payloads.single as Map<String, Object?>;
      expect(payload['dryRun'], isTrue);
      expect(payload['kind'], 'route');
      expect(payload['written'], isEmpty);
      expect(payload['files'], <String>['lib/routes/cart_route.dart']);
      expect(
        File('${dir.path}/lib/routes/cart_route.dart').existsSync(),
        isFalse,
      );
      expect(File('${dir.path}/pubspec.yaml').readAsStringSync(), before);
    });

    test('reports JSON with the pubspec change after apply', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, [
        'generate',
        'route',
        'cart',
      ], json: true);
      expect(result.exitCode, ExitCodes.success);
      final payload = result.output.payloads.single as Map<String, Object?>;
      expect(payload['dryRun'], isFalse);
      expect(payload['written'], <String>['lib/routes/cart_route.dart']);
      expect(payload['pubspec'], <String, Object?>{
        'changed': true,
        'added': <String>['logixa_router'],
      });
    });

    test('rejects unknown targets, bad names and missing arguments', () async {
      final dir = await _flutterProject();
      expect(
        (await _runIn(dir, ['generate', 'widget', 'x'])).exitCode,
        ExitCodes.usage,
      );
      expect(
        (await _runIn(dir, ['generate', 'model', 'Bad-Name'])).exitCode,
        ExitCodes.usage,
      );
      expect(
        (await _runIn(dir, ['generate', 'model'])).exitCode,
        ExitCodes.usage,
      );
      expect(
        (await _runIn(dir, ['generate', 'model', 'x', '--bogus'])).exitCode,
        ExitCodes.usage,
      );
    });

    test('requires a pubspec.yaml', () async {
      final dir = await Directory.systemTemp.createTemp('logixa_gen_empty_');
      addTearDown(() => dir.delete(recursive: true));
      final result = await _runIn(dir, ['generate', 'model', 'x']);
      expect(result.exitCode, ExitCodes.project);
    });

    test('--help prints usage and options', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, ['generate', '--help']);
      expect(result.exitCode, ExitCodes.success);
      expect(result.output.lines.join('\n'), contains('--no-pubspec'));
    });
  });

  group('generate template helpers', () {
    test('validateGenerateName accepts locales and snake_case', () {
      expect(validateGenerateName(GenerateKind.i18n, 'ar'), isEmpty);
      expect(validateGenerateName(GenerateKind.i18n, 'ara'), isEmpty);
      expect(validateGenerateName(GenerateKind.i18n, 'AR'), isNotEmpty);
      expect(validateGenerateName(GenerateKind.model, 'order_item'), isEmpty);
      expect(validateGenerateName(GenerateKind.model, 'Order'), isNotEmpty);
    });

    test('buildGeneratePlan throws for invalid names and project shapes', () {
      expect(
        () => buildGeneratePlan(
          const GenerateRequest(
            kind: GenerateKind.model,
            name: 'Bad',
            projectName: 'p',
            isFlutter: true,
          ),
        ),
        throwsA(isA<InvalidGenerateName>()),
      );
      expect(
        () => buildGeneratePlan(
          const GenerateRequest(
            kind: GenerateKind.route,
            name: 'home',
            projectName: 'p',
            isFlutter: false,
          ),
        ),
        throwsA(isA<GenerateNotSupported>()),
      );
    });
  });
}
