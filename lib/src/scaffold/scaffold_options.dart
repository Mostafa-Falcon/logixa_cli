/// Options controlling what a `create` / `init` scaffold generates.
library;

/// The kind of project to scaffold.
enum ScaffoldKind {
  /// A Flutter application (`flutter run`).
  flutterApp,

  /// A pure Dart package / CLI (`dart run`).
  dartPackage,
}

/// Which Logixa capabilities the generated project should wire in.
///
/// Each flag adds the dependency and the starter code that shows the
/// capability in action. All Logixa packages are optional: a project with no
/// flags is still a valid, runnable Flutter/Dart starter.
class ScaffoldFeatures {
  /// Creates a feature set.
  const ScaffoldFeatures({
    this.state = true,
    this.designSystem = false,
    this.router = false,
    this.logger = false,
    this.math = false,
    this.dbSync = false,
  });

  /// `logixa_state` — always on for the starter app (signals + scoped store).
  final bool state;

  /// `logixa_design_system` — Flutter-only UI kit.
  final bool designSystem;

  /// `logixa_router` — typed routing.
  final bool router;

  /// `logixa_logger` — structured logging wired to `LxStateEngine.observer`.
  final bool logger;

  /// `logixa_math` — pure Dart math (ERP/payroll/geodesy helpers).
  final bool math;

  /// `logixa_db_sync` — offline-first sync (requires a backend at runtime).
  final bool dbSync;

  /// Pub package names selected by this feature set, in a stable order.
  List<String> get packages => <String>[
    if (state) 'logixa_state',
    if (designSystem) 'logixa_design_system',
    if (router) 'logixa_router',
    if (logger) 'logixa_logger',
    if (math) 'logixa_math',
    if (dbSync) 'logixa_db_sync',
  ];

  /// Returns a copy with the given flags overridden.
  ScaffoldFeatures copyWith({
    bool? state,
    bool? designSystem,
    bool? router,
    bool? logger,
    bool? math,
    bool? dbSync,
  }) => ScaffoldFeatures(
    state: state ?? this.state,
    designSystem: designSystem ?? this.designSystem,
    router: router ?? this.router,
    logger: logger ?? this.logger,
    math: math ?? this.math,
    dbSync: dbSync ?? this.dbSync,
  );

  /// JSON-friendly view of the selected features.
  Map<String, bool> toJson() => <String, bool>{
    'state': state,
    'designSystem': designSystem,
    'router': router,
    'logger': logger,
    'math': math,
    'dbSync': dbSync,
  };
}

/// Everything the scaffolder needs to build a project plan.
class ScaffoldOptions {
  /// Creates scaffold options.
  const ScaffoldOptions({
    required this.name,
    required this.kind,
    this.description = '',
    this.organization = 'com.example',
    this.features = const ScaffoldFeatures(),
    this.withTests = true,
    this.withAnalysisOptions = true,
  });

  /// Package name (valid Dart identifier, snake_case).
  final String name;

  /// Flutter app or pure Dart package.
  final ScaffoldKind kind;

  /// Optional one-line description written to `pubspec.yaml`.
  final String description;

  /// Reverse-DNS organization used for Android/iOS bundle identifiers.
  final String organization;

  /// Logixa capabilities to wire into the starter.
  final ScaffoldFeatures features;

  /// Whether to generate a starter test.
  final bool withTests;

  /// Whether to generate `analysis_options.yaml` with strict lints.
  final bool withAnalysisOptions;

  /// Whether the generated project is a Flutter app.
  bool get isFlutter => kind == ScaffoldKind.flutterApp;

  /// Dart SDK constraint written to `pubspec.yaml`.
  String get dartConstraint => isFlutter ? '^3.13.0' : '^3.13.0';

  /// Flutter SDK constraint written to `pubspec.yaml` for Flutter apps.
  String? get flutterConstraint => isFlutter ? '>=3.47.0' : null;

  /// Human title derived from [name] (`my_app` -> `My App`).
  String get title => name
      .split('_')
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');

  /// Validates [name] and returns a list of problems (empty when valid).
  static List<String> validateName(String name) {
    final problems = <String>[];
    if (name.isEmpty) {
      problems.add('Package name is required.');
      return problems;
    }
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(name)) {
      problems.add(
        'Package name must be lower_snake_case starting with a letter '
        '(got "$name").',
      );
    }
    const reserved = <String>{
      'abstract',
      'as',
      'assert',
      'async',
      'await',
      'break',
      'case',
      'catch',
      'class',
      'const',
      'continue',
      'default',
      'do',
      'else',
      'enum',
      'extends',
      'false',
      'final',
      'finally',
      'for',
      'if',
      'implements',
      'import',
      'in',
      'is',
      'late',
      'new',
      'null',
      'on',
      'operator',
      'part',
      'required',
      'rethrow',
      'return',
      'super',
      'switch',
      'this',
      'throw',
      'true',
      'try',
      'typedef',
      'var',
      'void',
      'while',
      'with',
      'yield',
    };
    if (reserved.contains(name)) {
      problems.add('Package name "$name" is a reserved Dart keyword.');
    }
    return problems;
  }
}
