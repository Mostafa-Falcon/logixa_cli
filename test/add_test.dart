import 'dart:io';

import 'package:logixa_cli/logixa_cli.dart';
import 'package:test/test.dart';

Future<({int exitCode, BufferOutputSink output})> _runIn(
  Directory directory,
  List<String> arguments, {
  bool json = false,
  bool verbose = false,
}) async {
  final output = BufferOutputSink();
  final cli = LogixaCli(
    environmentProbe: EnvironmentProbe(
      runner: _NoopRunner(),
      workingDirectoryOverride: directory,
    ),
    outputFactory: (_) => output,
  );
  final exitCode = await cli.run([
    ...arguments,
    if (json) '--json',
    if (verbose) '--verbose',
  ]);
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
Future<Directory> _flutterProject() async {
  final dir = await Directory.systemTemp.createTemp('logixa_add_');
  addTearDown(() => dir.delete(recursive: true));
  File('${dir.path}/pubspec.yaml').writeAsStringSync('''
name: shop_app
environment:
  sdk: ^3.13.0
  flutter: ">=3.47.0"
dependencies:
  flutter:
    sdk: flutter
''');
  Directory('${dir.path}/lib').createSync();
  return dir;
}

void main() {
  group('add store', () {
    test('writes a store and its test', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, ['add', 'store', 'cart']);
      expect(result.exitCode, ExitCodes.success);

      final store = File('${dir.path}/lib/stores/cart_store.dart');
      expect(store.existsSync(), isTrue);
      final source = store.readAsStringSync();
      expect(source, contains('class CartStore extends LxStore'));
      expect(source, contains("signal<int>(0, debugLabel: 'cart.count')"));
      expect(source, contains('void increment()'));
      expect(source, contains('void reset()'));

      final test = File('${dir.path}/test/stores/cart_store_test.dart');
      expect(test.existsSync(), isTrue);
      expect(
        test.readAsStringSync(),
        contains("import 'package:shop_app/stores/cart_store.dart';"),
      );
    });

    test('JSON output lists the generated files', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, ['add', 'store', 'cart'], json: true);
      expect(result.exitCode, ExitCodes.success);
      final payload = result.output.payloads.single as Map<String, Object?>;
      expect(payload['ok'], isTrue);
      expect(payload['kind'], 'store');
      expect(payload['name'], 'cart');
      expect(payload['dryRun'], isFalse);
      expect(payload['files'], <String>[
        'lib/stores/cart_store.dart',
        'test/stores/cart_store_test.dart',
      ]);
    });

    test('skips the test file in a non-Flutter project', () async {
      final dir = await Directory.systemTemp.createTemp('logixa_add_dart_');
      addTearDown(() => dir.delete(recursive: true));
      File('${dir.path}/pubspec.yaml').writeAsStringSync('''
name: tool_pkg
environment:
  sdk: ^3.13.0
''');
      final result = await _runIn(dir, ['add', 'store', 'cart']);
      expect(result.exitCode, ExitCodes.success);
      expect(
        File('${dir.path}/lib/stores/cart_store.dart').existsSync(),
        isTrue,
      );
      expect(
        File('${dir.path}/test/stores/cart_store_test.dart').existsSync(),
        isFalse,
      );
    });
  });

  group('add screen', () {
    test('writes a Flutter screen with a scoped store', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, ['add', 'screen', 'checkout']);
      expect(result.exitCode, ExitCodes.success);
      final screen = File('${dir.path}/lib/screens/checkout_screen.dart');
      expect(screen.existsSync(), isTrue);
      final source = screen.readAsStringSync();
      expect(source, contains('class CheckoutScreen extends StatelessWidget'));
      expect(source, contains('LxScope<CheckoutStore>'));
      expect(source, contains('LxWatch('));
      expect(source, contains(r"'${store.count.value}'"));
    });

    test('is refused for a pure Dart project', () async {
      final dir = await Directory.systemTemp.createTemp('logixa_add_screen_');
      addTearDown(() => dir.delete(recursive: true));
      File('${dir.path}/pubspec.yaml').writeAsStringSync('name: pure\n');
      final result = await _runIn(dir, ['add', 'screen', 'home']);
      expect(result.exitCode, ExitCodes.project);
      expect(
        File('${dir.path}/lib/screens/home_screen.dart').existsSync(),
        isFalse,
      );
    });
  });

  group('add service / model', () {
    test('writes a service class', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, ['add', 'service', 'api_client']);
      expect(result.exitCode, ExitCodes.success);
      final source = File('${dir.path}/lib/services/api_client_service.dart')
          .readAsStringSync();
      expect(source, contains('class ApiClientService'));
      expect(source, contains('Future<String> fetch()'));
    });

    test('writes a model with value equality', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, ['add', 'model', 'order_item']);
      expect(result.exitCode, ExitCodes.success);
      final source = File('${dir.path}/lib/models/order_item.dart')
          .readAsStringSync();
      expect(source, contains('class OrderItem'));
      expect(source, contains('operator =='));
      expect(source, contains('int get hashCode'));
      expect(source, contains('copyWith'));
    });
  });

  group('safety and errors', () {
    test('refuses to overwrite an existing file', () async {
      final dir = await _flutterProject();
      final first = await _runIn(dir, ['add', 'store', 'cart']);
      expect(first.exitCode, ExitCodes.success);
      final path = '${dir.path}/lib/stores/cart_store.dart';
      File(path).writeAsStringSync('// my custom code');
      final second = await _runIn(dir, ['add', 'store', 'cart']);
      expect(second.exitCode, ExitCodes.project);
      expect(File(path).readAsStringSync(), '// my custom code');
    });

    test('--dry-run previews without writing', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, [
        'add',
        'model',
        'order_item',
        '--dry-run',
      ], json: true);
      expect(result.exitCode, ExitCodes.success);
      final payload = result.output.payloads.single as Map<String, Object?>;
      expect(payload['dryRun'], isTrue);
      expect(payload['written'], isEmpty);
      expect(
        File('${dir.path}/lib/models/order_item.dart').existsSync(),
        isFalse,
      );
    });

    test('rejects unknown targets, bad names and missing arguments', () async {
      final dir = await _flutterProject();
      expect(
        (await _runIn(dir, ['add', 'widget', 'x'])).exitCode,
        ExitCodes.usage,
      );
      expect(
        (await _runIn(dir, ['add', 'store', 'Bad-Name'])).exitCode,
        ExitCodes.usage,
      );
      expect((await _runIn(dir, ['add', 'store'])).exitCode, ExitCodes.usage);
      expect((await _runIn(dir, ['add'])).exitCode, ExitCodes.usage);
      expect(
        (await _runIn(dir, ['add', 'store', 'cart', '--bogus'])).exitCode,
        ExitCodes.usage,
      );
    });

    test('requires a pubspec.yaml', () async {
      final dir = await Directory.systemTemp.createTemp('logixa_add_empty_');
      addTearDown(() => dir.delete(recursive: true));
      final result = await _runIn(dir, ['add', 'model', 'order_item']);
      expect(result.exitCode, ExitCodes.project);
    });

    test('--help prints usage and exits 0', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, ['add', '--help']);
      expect(result.exitCode, ExitCodes.success);
      final help = result.output.lines.join('\n');
      expect(help, contains('logixa add <store|screen|service|model> <name>'));
      expect(help, contains('--dry-run'));
    });

    test('--verbose mirrors structured log records to stderr', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, [
        'add',
        'model',
        'order_item',
      ], verbose: true);
      expect(result.exitCode, ExitCodes.success);
      final debug = result.output.debugLines.join('\n');
      expect(debug, contains('command.start'));
      expect(debug, contains('add.done'));
    });

    test('without --verbose nothing is written to the debug stream', () async {
      final dir = await _flutterProject();
      final result = await _runIn(dir, ['add', 'model', 'order_item']);
      expect(result.exitCode, ExitCodes.success);
      expect(result.output.debugLines, isEmpty);
    });
  });

  group('feature template helpers', () {
    test('pascalCase and camelCase', () {
      expect(pascalCase('cart_item'), 'CartItem');
      expect(camelCase('cart_item'), 'cartItem');
      expect(pascalCase('cart'), 'Cart');
      expect(camelCase('cart'), 'cart');
    });

    test('validateFeatureName rejects invalid names', () {
      expect(validateFeatureName('cart_item'), isEmpty);
      expect(validateFeatureName(''), isNotEmpty);
      expect(validateFeatureName('Cart'), isNotEmpty);
      expect(validateFeatureName('class'), isNotEmpty);
    });

    test('buildFeaturePlan throws InvalidFeatureName for bad names', () {
      expect(
        () => buildFeaturePlan(
          const FeatureRequest(
            kind: FeatureKind.model,
            name: 'Bad',
            projectName: 'x',
            isFlutter: false,
          ),
        ),
        throwsA(isA<InvalidFeatureName>()),
      );
    });
  });
}
