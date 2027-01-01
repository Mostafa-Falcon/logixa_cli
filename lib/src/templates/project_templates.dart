import 'package:logixa_cli/src/scaffold/scaffold_options.dart';
import 'package:logixa_cli/src/scaffold/scaffold_plan.dart';

/// Pub dependencies emitted in `pubspec.yaml` for [options].
///
/// `logixa_state` is pure Dart, so it works in both Flutter and Dart projects.
/// Every other Logixa package is optional and only listed when selected.
List<String> scaffoldDependencies(ScaffoldOptions options) {
  final features = options.features;
  final deps = <String>[
    if (features.state) 'logixa_state',
    if (options.isFlutter && features.designSystem) 'logixa_design_system',
    if (features.router) 'logixa_router',
    if (features.logger) 'logixa_logger',
    if (features.math) 'logixa_math',
    if (features.dbSync) 'logixa_db_sync',
  ];
  return deps;
}

/// Builds the `pubspec.yaml` for a scaffolded project.
String pubspecTemplate(ScaffoldOptions options) {
  final description = options.description.isEmpty
      ? 'A new Logixa project.'
      : options.description.replaceAll(RegExp(r'\s+'), ' ').trim();
  final buffer = StringBuffer()
    ..writeln('name: ${options.name}')
    ..writeln('description: "${_yamlEscape(description)}"')
    ..writeln('publish_to: "none"')
    ..writeln('version: 0.1.0+1')
    ..writeln()
    ..writeln('environment:')
    ..writeln('  sdk: ${options.dartConstraint}');
  final flutterConstraint = options.flutterConstraint;
  if (flutterConstraint != null) {
    buffer.writeln('  flutter: "$flutterConstraint"');
  }
  buffer
    ..writeln()
    ..writeln('dependencies:');
  if (options.isFlutter) {
    buffer
      ..writeln('  flutter:')
      ..writeln('    sdk: flutter');
  }
  final deps = scaffoldDependencies(options)..sort();
  for (final package in deps) {
    buffer.writeln('  $package: any');
  }
  buffer
    ..writeln()
    ..writeln('dev_dependencies:');
  if (options.isFlutter) {
    buffer
      ..writeln('  flutter_test:')
      ..writeln('    sdk: flutter')
      ..writeln('  flutter_lints: ^6.0.0');
  } else {
    buffer.writeln('  test: ^1.34.0');
  }
  if (options.isFlutter) {
    buffer
      ..writeln()
      ..writeln('flutter:')
      ..writeln('  uses-material-design: true');
  }
  return buffer.toString();
}

/// Builds a strict `analysis_options.yaml`.
///
/// Flutter apps include `flutter_lints`; pure Dart packages use the analyzer's
/// default rules plus a small explicit set, so they have no extra dependency.
String analysisOptionsTemplate(ScaffoldOptions options) => options.isFlutter
    ? '''
include: package:flutter_lints/flutter.yaml

linter:
  rules:
    prefer_const_constructors: true
    prefer_final_locals: true
    avoid_print: true
'''
    : '''
linter:
  rules:
    prefer_const_constructors: true
    prefer_final_locals: true
    avoid_print: true
    avoid_unused_constructor_parameters: true
    unawaited_futures: true
''';

/// Builds `.gitignore`.
String gitignoreTemplate() => '''
.dart_tool/
.packages
build/
.flutter-plugins
.flutter-plugins-dependencies
.pub-cache/
.pub/
*.iml
.idea/
.vscode/
.DS_Store
''';

/// Builds the project `README.md`.
String readmeTemplate(ScaffoldOptions options) {
  final deps = scaffoldDependencies(options);
  final packageLines = deps.isEmpty
      ? 'No Logixa packages wired yet.\n'
      : deps.map((name) => '- `$name`').join('\n');
  final tool = options.isFlutter ? 'flutter' : 'dart';
  return '''
# ${options.title}

${options.description.isEmpty ? 'Generated with `logixa create project`.' : options.description}

## Getting started

```bash
cd ${options.name}
$tool pub get
$tool run
$tool test
```

## Logixa packages

$packageLines

## Structure

- `lib/main.dart` — application entry point
${options.isFlutter ? '- `lib/home_page.dart` — starter screen\n- `lib/i18n.dart` — English and Arabic translations\n' : ''}- `test/` — starter tests
- `pubspec.yaml` — dependencies and SDK constraints
''';
}

/// Builds the entry point `lib/main.dart` for the selected options.
String mainTemplate(ScaffoldOptions options) {
  if (options.isFlutter) {
    return _flutterMain(options);
  }
  return _dartMain(options);
}

String _flutterMain(ScaffoldOptions options) {
  final features = options.features;
  final pascal = _pascal(options.name);
  final packageImports = <String>[
    'flutter/material.dart',
    'logixa_state/logixa_state.dart',
    if (features.designSystem) 'logixa_design_system/logixa_design_system.dart',
    if (features.router) 'logixa_router/logixa_router.dart',
    if (features.logger) 'logixa_logger/logixa_logger.dart',
  ]..sort();
  final imports = StringBuffer();
  for (final uri in packageImports) {
    imports.writeln("import 'package:$uri';");
  }
  imports
    ..writeln()
    ..writeln("import 'home_page.dart';")
    ..writeln("import 'i18n.dart';");
  final topLevel = StringBuffer();
  void separate() {
    if (topLevel.isNotEmpty) topLevel.writeln();
  }

  if (features.designSystem) {
    separate();
    topLevel
      ..writeln('/// Material themes built from the Logixa design tokens.')
      ..writeln('final _theme = LxTheme.build(LxTokens.fallback);')
      ..writeln('final _darkTheme = LxTheme.build(LxTokens.darkFallback);');
  }
  if (features.router) {
    separate();
    topLevel.writeln(_routerSetup.trimRight());
  }
  if (features.logger) {
    separate();
    topLevel.writeln(_loggerSetup(options.name).trimRight());
  }
  final observerWire = features.logger ? _observerWire() : '';
  final themeLines = features.designSystem
      ? '      theme: _theme,\n      darkTheme: _darkTheme,\n'
      : '';
  final routerLines = features.router ? '      routes: _routes,\n' : '';
  final header = StringBuffer()
    ..writeln('void main() {')
    ..write(observerWire)
    ..writeln('  runApp(const ${pascal}App());')
    ..writeln('}')
    ..writeln();
  final topText = topLevel.toString();
  final topSeparator = topText.isEmpty ? '' : '\n';
  return '$imports\n$topText$topSeparator$header'
      'class ${pascal}App extends StatelessWidget {\n'
      '  const ${pascal}App({super.key});\n'
      '\n'
      '  @override\n'
      '  Widget build(BuildContext context) {\n'
      '    return LxMaterialApp(\n'
      "      title: '${_dartString(options.title)}',\n"
      '$themeLines'
      '$routerLines'
      '      i18n: i18n,\n'
      '      home: const HomePage(),\n'
      '    );\n'
      '  }\n'
      '}\n';
}

String _dartMain(ScaffoldOptions options) {
  final features = options.features;
  final imports = <String>[
    'package:logixa_state/core.dart',
    if (features.logger) 'package:logixa_logger/logixa_logger.dart',
    if (features.math) 'package:logixa_math/logixa_math.dart',
    if (features.router) 'package:logixa_router/logixa_router.dart',
  ]..sort();
  final importBlock = StringBuffer();
  for (final uri in imports) {
    importBlock.writeln("import '$uri';");
  }
  final topLevel = StringBuffer();
  void separate() {
    if (topLevel.isNotEmpty) topLevel.writeln();
  }

  if (features.logger) {
    separate();
    topLevel.writeln(_loggerSetup(options.name).trimRight());
  }
  if (features.math) {
    separate();
    topLevel.writeln(_mathDemo.trimRight());
  }
  if (features.router) {
    separate();
    topLevel.writeln(_routerDemo.trimRight());
  }
  final observerWire = features.logger ? '${_observerWire()}\n' : '';
  final body = StringBuffer()
    ..writeln('void main()${features.router ? ' async' : ''} {')
    ..write(observerWire)
    ..writeln('  final counter = CounterStore()')
    ..writeln('    ..increment()')
    ..writeln('    ..increment();')
    ..writeln(r"  print('count: ${counter.count.value}');");
  if (features.math) {
    body.writeln('  _demoMath();');
  }
  if (features.router) {
    body
      ..writeln()
      ..writeln('  await _demoRouter();');
  }
  body.writeln('  counter.dispose();');
  if (features.logger) {
    body.writeln(
      "  _logger.info('counter incremented', "
      "context: {'count': counter.count.value});",
    );
  }
  body
    ..writeln('}')
    ..writeln()
    ..writeln('/// Example store using `logixa_state` signals.')
    ..writeln('class CounterStore extends LxStore {')
    ..writeln(
      "  late final count = signal<int>(0, debugLabel: '${options.name}.count');",
    )
    ..writeln()
    ..writeln('  void increment() => count.update((value) => value + 1);')
    ..writeln('}');
  final topText = topLevel.toString();
  final topSeparator = topText.isEmpty ? '\n' : '\n\n';
  final importText = importBlock.toString().trimRight();
  return '$importText\n$topText$topSeparator$body';
}

const String _mathDemo = r'''
/// Shows `logixa_math` working without any setup.
void _demoMath() {
  final rounded = Numbers.roundTo(2.345, 2);
  print('math: ${rounded.toStringAsFixed(2)}');
}
''';

const String _routerDemo = r'''
/// Shows `logixa_router` matching a typed route without Flutter.
Future<void> _demoRouter() async {
  final router = LxRouter(
    routes: const <LxRoute>[LxRoute(name: 'home', path: '/')],
  );
  await router.go('/');
  print('route: ${router.current?.location}');
  router.dispose();
}
''';

const String _routerSetup = '''
/// Route table kept in sync with the screen it points to.
final Map<String, WidgetBuilder> _routes = <String, WidgetBuilder>{
  LxRoute(name: 'home', path: '/').name: (_) => const HomePage(),
};
''';

String _loggerSetup(String name) =>
    '''
/// Module-scoped logger: records state lifecycle events in development.
final _logger = LogPipeline(
  minLevel: LogLevel.debug,
  sinks: [ConsoleLogSink()],
).module('$name');
''';

String _observerWire() => '''
  // Route state lifecycle events into the structured logger.
  LxStateEngine.observer = LxCallbackStateObserver(
    (event, data, {error, stackTrace}) {
      if (error != null) {
        _logger.error(
          event,
          context: data,
          error: error,
          stackTrace: stackTrace,
        );
      } else {
        _logger.debug(event, context: data);
      }
    },
  );
''';

/// Builds the starter `i18n.dart` controller shared by Flutter and Dart apps.
///
/// The i18n types live in the Flutter entry point of `logixa_state`, so this
/// file is only generated for Flutter projects.
String i18nTemplate(ScaffoldOptions options) =>
    '''
import 'package:logixa_state/logixa_state.dart';

/// Shared translations for the generated app (English + Arabic).
final i18n = LxI18n(
  translations: LxTranslations(<String, Map<String, LxTranslation>>{
    'en': <String, LxTranslation>{
      'app.title': '${_dartString(options.title)}',
      'counter.label': 'Count',
      'counter.increment': 'Increment',
    },
    'ar': <String, LxTranslation>{
      'app.title': 'تطبيق لوجيكسا',
      'counter.label': 'العدد',
      'counter.increment': 'زيادة',
    },
  }),
  supportedLocales: const <LxLocale>[LxLocale.en, LxLocale.ar],
  defaultLocale: LxLocale.en,
  fallbackLocale: LxLocale.en,
);
''';

/// Builds a Flutter starter screen with a scoped `LxStore`.
String homePageTemplate() => r'''
import 'package:flutter/material.dart';
import 'package:logixa_state/logixa_state.dart';

/// Starter screen: a `CounterStore` provided to the subtree via `LxScope`.
///
/// `LxWatch` rebuilds only this subtree when `store.count` changes.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return LxScope<CounterStore>(
      create: (_) => CounterStore(),
      child: Scaffold(
        appBar: AppBar(title: const LxText('app.title')),
        body: Center(
          child: LxWatch((context) {
            final store = context.readLx<CounterStore>();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const LxText('counter.label'),
                Text(
                  '${store.count.value}',
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: store.increment,
                  child: const LxText('counter.increment'),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }
}

/// Example store: owns a signal and the actions that mutate it.
class CounterStore extends LxStore {
  late final count = signal<int>(0, debugLabel: 'counter.count');

  void increment() => count.update((value) => value + 1);
}
''';

/// Builds a starter test for the scaffolded project.
String testTemplate(ScaffoldOptions options) {
  if (options.isFlutter) {
    return '''
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:${options.name}/home_page.dart';
import 'package:${options.name}/main.dart';

void main() {
  testWidgets('app starts and increments the counter', (tester) async {
    await tester.pumpWidget(const ${_pascal(options.name)}App());
    await tester.pumpAndSettle();

    expect(find.text('0'), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    await tester.pump();

    expect(find.text('1'), findsOneWidget);
  });

  test('CounterStore increments', () {
    final store = CounterStore();
    addTearDown(store.dispose);
    store.increment();
    expect(store.count.value, 1);
  });
}
''';
  }
  return '''
import 'package:logixa_state/core.dart';
import 'package:test/test.dart';

void main() {
  test('CounterStore increments', () {
    final store = CounterStore();
    addTearDown(store.dispose);
    store.increment();
    expect(store.count.value, 1);
  });
}

class CounterStore extends LxStore {
  late final count = signal<int>(0, debugLabel: 'counter.count');

  void increment() => count.update((value) => value + 1);
}
''';
}

/// Builds the full file plan for a new project.
ScaffoldPlan buildCreatePlan(ScaffoldOptions options) {
  final files = <ScaffoldFile>[
    ScaffoldFile(path: 'pubspec.yaml', content: pubspecTemplate(options)),
    ScaffoldFile(path: 'README.md', content: readmeTemplate(options)),
    ScaffoldFile(path: '.gitignore', content: gitignoreTemplate()),
    if (options.withAnalysisOptions)
      ScaffoldFile(
        path: 'analysis_options.yaml',
        content: analysisOptionsTemplate(options),
      ),
    ScaffoldFile(path: 'lib/main.dart', content: mainTemplate(options)),
    if (options.isFlutter) ...<ScaffoldFile>[
      ScaffoldFile(path: 'lib/i18n.dart', content: i18nTemplate(options)),
      ScaffoldFile(path: 'lib/home_page.dart', content: homePageTemplate()),
    ],
    if (options.withTests)
      ScaffoldFile(path: 'test/app_test.dart', content: testTemplate(options)),
  ];
  final kindLabel = options.isFlutter ? 'Flutter app' : 'Dart package';
  final deps = scaffoldDependencies(options);
  return ScaffoldPlan(
    files: files,
    summary:
        '$kindLabel "${options.name}" with '
        '${deps.isEmpty ? 'no Logixa packages' : deps.join(', ')}',
    notes: [
      'Next: cd ${options.name} && ${options.isFlutter ? 'flutter' : 'dart'} pub get',
      'Run the starter test: ${options.isFlutter ? 'flutter' : 'dart'} test',
    ],
  );
}

/// Escapes text for a single-line YAML double-quoted scalar.
String _yamlEscape(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll('"', r'\"');

/// Escapes text for a Dart single-quoted string literal.
String _dartString(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

String _pascal(String snake) => snake
    .split('_')
    .where((part) => part.isNotEmpty)
    .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
    .join();
