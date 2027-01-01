import 'package:logixa_cli/src/scaffold/scaffold_plan.dart';

/// Kinds of feature slice `logixa add` can generate.
enum FeatureKind {
  /// An `LxStore` with a signal, an action and a unit test.
  store,

  /// A Flutter screen with a scoped store.
  screen,

  /// A plain Dart service class.
  service,

  /// An immutable data class.
  model,
}

/// Everything the feature generator needs.
class FeatureRequest {
  /// Creates a feature request.
  const FeatureRequest({
    required this.kind,
    required this.name,
    required this.projectName,
    required this.isFlutter,
  });

  /// What to generate.
  final FeatureKind kind;

  /// Feature name in snake_case (e.g. `cart_item`).
  final String name;

  /// Owning package name from `pubspec.yaml`.
  final String projectName;

  /// Whether the project is a Flutter app.
  final bool isFlutter;
}

/// Plan for one generated feature slice.
class FeaturePlan {
  /// Creates a feature plan.
  const FeaturePlan({required this.files, required this.summary});

  /// Files to write.
  final List<ScaffoldFile> files;

  /// One-line human summary.
  final String summary;

  /// Relative paths of every planned file.
  List<String> get paths => [for (final file in files) file.path];
}

/// Validates a feature name and returns a list of problems (empty when valid).
List<String> validateFeatureName(String name) {
  final problems = <String>[];
  if (name.isEmpty) {
    problems.add('Feature name is required.');
    return problems;
  }
  if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(name)) {
    problems.add(
      'Feature name must be lower_snake_case starting with a letter '
      '(got "$name").',
    );
  }
  const reserved = <String>{
    'class',
    'const',
    'enum',
    'extends',
    'final',
    'for',
    'if',
    'import',
    'in',
    'is',
    'new',
    'return',
    'switch',
    'this',
    'var',
    'void',
    'while',
    'with',
  };
  if (reserved.contains(name)) {
    problems.add('Feature name "$name" is a reserved Dart keyword.');
  }
  return problems;
}

/// Thrown when a feature name is not valid snake_case.
class InvalidFeatureName implements Exception {
  /// Creates the error for [name] with [problems].
  const InvalidFeatureName(this.name, this.problems);

  /// The rejected name.
  final String name;

  /// Human-readable problems.
  final List<String> problems;

  @override
  String toString() => problems.join(' ');
}

/// Builds the file plan for [request].
///
/// Throws [InvalidFeatureName] when `request.name` is not valid snake_case.
FeaturePlan buildFeaturePlan(FeatureRequest request) {
  final problems = validateFeatureName(request.name);
  if (problems.isNotEmpty) {
    throw InvalidFeatureName(request.name, problems);
  }
  final pascal = pascalCase(request.name);
  final kind = request.kind;
  return switch (kind) {
    FeatureKind.store => FeaturePlan(
      summary: 'store "$pascal" in lib/stores/',
      files: <ScaffoldFile>[
        ScaffoldFile(
          path: 'lib/stores/${request.name}_store.dart',
          content: storeTemplate(
            name: request.name,
            pascal: pascal,
            projectName: request.projectName,
          ),
        ),
        if (request.isFlutter)
          ScaffoldFile(
            path: 'test/stores/${request.name}_store_test.dart',
            content: storeTestTemplate(
              name: request.name,
              pascal: pascal,
              projectName: request.projectName,
            ),
          ),
      ],
    ),
    FeatureKind.screen => FeaturePlan(
      summary: 'screen "$pascal" in lib/screens/',
      files: <ScaffoldFile>[
        ScaffoldFile(
          path: 'lib/screens/${request.name}_screen.dart',
          content: screenTemplate(
            name: request.name,
            pascal: pascal,
            projectName: request.projectName,
          ),
        ),
      ],
    ),
    FeatureKind.service => FeaturePlan(
      summary: 'service "$pascal" in lib/services/',
      files: <ScaffoldFile>[
        ScaffoldFile(
          path: 'lib/services/${request.name}_service.dart',
          content: serviceTemplate(
            name: request.name,
            pascal: pascal,
            projectName: request.projectName,
          ),
        ),
      ],
    ),
    FeatureKind.model => FeaturePlan(
      summary: 'model "$pascal" in lib/models/',
      files: <ScaffoldFile>[
        ScaffoldFile(
          path: 'lib/models/${request.name}.dart',
          content: modelTemplate(name: request.name, pascal: pascal),
        ),
      ],
    ),
  };
}

/// Converts `cart_item` to `CartItem`.
String pascalCase(String snake) => snake
    .split('_')
    .where((part) => part.isNotEmpty)
    .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
    .join();

/// Converts `cart_item` to `cartItem`.
String camelCase(String snake) {
  final pascal = pascalCase(snake);
  if (pascal.isEmpty) return pascal;
  return '${pascal[0].toLowerCase()}${pascal.substring(1)}';
}

/// Generates a `LxStore` with a count signal and an increment action.
String storeTemplate({
  required String name,
  required String pascal,
  required String projectName,
}) =>
    '''
import 'package:logixa_state/logixa_state.dart';

/// Store for "$name".
///
/// Owns the feature's reactive state and the actions that mutate it. Create
/// one per scope (or per screen) and dispose it when the scope ends.
class ${pascal}Store extends LxStore {
  /// Current count for "$name".
  late final count = signal<int>(0, debugLabel: '$name.count');

  /// Increments [count] by one.
  void increment() => count.update((value) => value + 1);

  /// Resets [count] to zero.
  void reset() => count.value = 0;
}
''';

/// Generates a unit test for the `LxStore` produced by [storeTemplate].
String storeTestTemplate({
  required String name,
  required String pascal,
  required String projectName,
}) =>
    '''
import 'package:$projectName/stores/${name}_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('${pascal}Store increments and resets', () {
    final store = ${pascal}Store();
    addTearDown(store.dispose);

    expect(store.count.value, 0);
    store.increment();
    expect(store.count.value, 1);
    store.reset();
    expect(store.count.value, 0);
  });
}
''';

/// Generates a Flutter screen with a scoped store and `LxWatch`.
String screenTemplate({
  required String name,
  required String pascal,
  required String projectName,
}) =>
    '''
import 'package:flutter/material.dart';
import 'package:logixa_state/logixa_state.dart';

/// Screen for "$name".
///
/// Provides a `${pascal}Store` to the subtree and rebuilds only the watched
/// section when its state changes.
class ${pascal}Screen extends StatelessWidget {
  /// Creates the screen.
  const ${pascal}Screen({super.key});

  @override
  Widget build(BuildContext context) {
    return LxScope<${pascal}Store>(
      create: (_) => ${pascal}Store(),
      child: Scaffold(
        appBar: AppBar(title: const Text('$pascal')),
        body: Center(
          child: LxWatch((context) {
            final store = context.readLx<${pascal}Store>();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '\${store.count.value}',
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: store.increment,
                  child: const Text('Increment'),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }
}

/// Store backing [${pascal}Screen].
class ${pascal}Store extends LxStore {
  /// Current count for "$name".
  late final count = signal<int>(0, debugLabel: '$name.count');

  /// Increments [count] by one.
  void increment() => count.update((value) => value + 1);
}
''';

/// Generates a plain Dart service class.
String serviceTemplate({
  required String name,
  required String pascal,
  required String projectName,
}) =>
    '''
/// Service for "$name".
///
/// Holds the feature's I/O and business rules; keep it free of widget code so
/// it can be unit-tested and reused from stores.
class ${pascal}Service {
  /// Creates the service.
  ${pascal}Service();

  /// Runs the service's main operation.
  Future<String> fetch() async => '$name';
}
''';

/// Generates an immutable model class with value equality.
String modelTemplate({required String name, required String pascal}) =>
    '''
/// Immutable model for "$name".
class $pascal {
  /// Creates a $pascal.
  const $pascal({
    required this.id,
    required this.title,
  });

  /// Unique identifier.
  final String id;

  /// Human-readable title.
  final String title;

  /// Returns a copy with the given fields replaced.
  $pascal copyWith({String? id, String? title}) => $pascal(
    id: id ?? this.id,
    title: title ?? this.title,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is $pascal && other.id == id && other.title == title;

  @override
  int get hashCode => Object.hash(id, title);

  @override
  String toString() => '$pascal(id: \$id, title: \$title)';
}
''';
