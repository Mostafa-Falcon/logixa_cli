import 'package:logixa_cli/src/environment/version.dart';

/// Error raised when a registry document does not match the registry schema.
///
/// The message always names the offending field path (`packages[2].id`) so a
/// broken `registry.json` is fixed in seconds instead of a cryptic cast error.
class RegistryFormatException implements Exception {
  /// Creates a registry format error.
  const RegistryFormatException(this.path, this.message);

  /// JSON path of the invalid value (`packages[0].environment.dart`).
  final String path;

  /// What was expected and what was found.
  final String message;

  @override
  String toString() => 'Invalid registry at $path: $message';
}

/// Validates a decoded registry document against the registry schema (v1).
///
/// This is a hand-written validator for exactly the schema in
/// `schema/registry.schema.json`; it mirrors the JSON Schema rules (required
/// keys, `additionalProperties: false`, enums, patterns, minItems) so the CLI
/// has no runtime dependency beyond `dart:convert`.
abstract final class RegistryValidator {
  /// The only schema version this CLI understands.
  static const int supportedSchemaVersion = 1;

  /// Validates [json] and returns a list of human-readable violations.
  ///
  /// An empty list means the document is valid.
  static List<String> validate(Object? json) {
    final errors = <String>[];
    if (json is! Map) {
      return ['Document must be a JSON object.'];
    }
    _checkKeys(
      json,
      path: r'$',
      required: const ['schemaVersion', 'source', 'packages'],
      allowed: const ['schemaVersion', 'source', 'packages', 'ecosystem'],
      errors: errors,
    );

    final version = json['schemaVersion'];
    if (version is! int) {
      errors.add(r'$.schemaVersion must be an integer.');
    } else if (version != supportedSchemaVersion) {
      errors.add(
        r'$.schemaVersion must be '
        '$supportedSchemaVersion (found $version).',
      );
    }

    final source = json['source'];
    if (source is! String || source.isEmpty) {
      errors.add(r'$.source must be a non-empty string.');
    }

    final packages = json['packages'];
    if (packages is! List) {
      errors.add(r'$.packages must be an array.');
    } else if (packages.isEmpty) {
      errors.add(r'$.packages must contain at least one package.');
    } else {
      final seenIds = <String>{};
      final seenNames = <String>{};
      for (var i = 0; i < packages.length; i++) {
        final errorCount = errors.length;
        _validatePackage(
          packages[i],
          r'$.packages['
          '$i]',
          errors,
        );
        if (errors.length == errorCount && packages[i] is Map) {
          final id = (packages[i] as Map)['id'] as String;
          final name = (packages[i] as Map)['packageName'] as String;
          if (!seenIds.add(id)) {
            errors.add(
              r'$.packages['
              '$i].id duplicates "$id".',
            );
          }
          if (!seenNames.add(name)) {
            errors.add(
              r'$.packages['
              '$i].packageName duplicates "$name".',
            );
          }
        }
      }
    }

    final ecosystem = json['ecosystem'];
    if (ecosystem != null) {
      _validateEcosystem(ecosystem, errors);
    }
    return errors;
  }

  /// Validates [json] and throws a [RegistryFormatException] on the first
  /// violation.
  static void requireValid(Object? json) {
    final errors = validate(json);
    if (errors.isNotEmpty) {
      throw RegistryFormatException(r'$', errors.join('\n'));
    }
  }

  static void _validatePackage(
    Object? value,
    String path,
    List<String> errors,
  ) {
    if (value is! Map) {
      errors.add('$path must be an object.');
      return;
    }
    _checkKeys(
      value,
      path: path,
      required: const [
        'id',
        'packageName',
        'title',
        'description',
        'repository',
        'platforms',
        'capabilities',
        'environment',
        'requiresBackend',
        'optional',
      ],
      allowed: const [
        'id',
        'packageName',
        'title',
        'description',
        'repository',
        'platforms',
        'capabilities',
        'environment',
        'requiresBackend',
        'optional',
      ],
      errors: errors,
      context: 'package entry',
    );

    _checkString(
      value,
      'id',
      path,
      errors,
      pattern: RegExp(r'^[a-z][a-z0-9-]*$'),
      patternHint:
          'lowercase letters, digits and hyphens, starting with a letter',
    );
    _checkString(
      value,
      'packageName',
      path,
      errors,
      pattern: RegExp(r'^logixa_[a-z0-9_]+$'),
      patternHint: 'a pub name starting with logixa_',
    );
    _checkString(value, 'title', path, errors);
    _checkString(value, 'description', path, errors);
    _checkString(
      value,
      'repository',
      path,
      errors,
      pattern: RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'),
      patternHint: 'owner/repo',
    );

    final platforms = value['platforms'];
    if (platforms is! List || platforms.isEmpty) {
      errors.add('$path.platforms must be a non-empty array.');
    } else {
      final seen = <String>{};
      for (var i = 0; i < platforms.length; i++) {
        final platform = platforms[i];
        if (platform is! String ||
            !const ['dart', 'flutter', 'backend'].contains(platform)) {
          errors.add(
            '$path.platforms[$i] must be one of dart, flutter, backend.',
          );
        } else if (platform == 'backend') {
          // Backend is a runtime requirement, not a host platform: keeping
          // it here would advertise a Flutter package as usable in a
          // standalone Dart project, which `pub get` cannot resolve.
          errors.add(
            '$path.platforms[$i]: "backend" is not a host platform; use '
            'requiresBackend: true and a real platform (dart/flutter).',
          );
        } else if (!seen.add(platform)) {
          errors.add('$path.platforms[$i] duplicates "$platform".');
        }
      }
    }

    final capabilities = value['capabilities'];
    if (capabilities is! List || capabilities.isEmpty) {
      errors.add('$path.capabilities must be a non-empty array.');
    } else {
      final seen = <String>{};
      for (var i = 0; i < capabilities.length; i++) {
        final capability = capabilities[i];
        if (capability is! String || capability.isEmpty) {
          errors.add('$path.capabilities[$i] must be a non-empty string.');
        } else if (!seen.add(capability)) {
          errors.add('$path.capabilities[$i] duplicates "$capability".');
        }
      }
    }

    final environment = value['environment'];
    if (environment is! Map) {
      errors.add('$path.environment must be an object.');
    } else {
      _checkKeys(
        environment,
        path: '$path.environment',
        required: const ['dart'],
        allowed: const ['dart', 'flutter'],
        errors: errors,
      );
      _checkConstraint(
        environment,
        'dart',
        '$path.environment',
        errors,
        required: true,
      );
      _checkConstraint(
        environment,
        'flutter',
        '$path.environment',
        errors,
        required: false,
      );
    }

    for (final key in const ['requiresBackend', 'optional']) {
      if (value[key] is! bool) {
        errors.add('$path.$key must be a boolean.');
      }
    }
  }

  static void _validateEcosystem(Object? value, List<String> errors) {
    if (value is! Map) {
      errors.add(r'$.ecosystem must be an object.');
      return;
    }
    _checkKeys(
      value,
      path: r'$.ecosystem',
      required: const [],
      allowed: const ['packageName', 'repository', 'role', 'publishToPubDev'],
      errors: errors,
    );
    for (final key in const ['packageName', 'repository', 'role']) {
      final v = value[key];
      if (v != null && v is! String) {
        errors.add(
          r'$.ecosystem.'
          '$key must be a string.',
        );
      }
    }
    final publish = value['publishToPubDev'];
    if (publish != null && publish != false) {
      errors.add(
        r'$.ecosystem.publishToPubDev must be false '
        '(logixa_ecosystem stays out of pub.dev by design).',
      );
    }
  }

  static void _checkKeys(
    Map<dynamic, dynamic> map, {
    required String path,
    required List<String> required,
    required List<String> allowed,
    required List<String> errors,
    String? context,
  }) {
    final label = context == null ? path : '$path ($context)';
    for (final key in required) {
      if (!map.containsKey(key)) {
        errors.add('$label is missing required key "$key".');
      }
    }
    for (final key in map.keys) {
      if (!allowed.contains(key)) {
        errors.add('$label has unknown key "$key".');
      }
    }
  }

  static void _checkString(
    Map<dynamic, dynamic> map,
    String key,
    String path,
    List<String> errors, {
    RegExp? pattern,
    String? patternHint,
  }) {
    final value = map[key];
    if (value is! String || value.isEmpty) {
      errors.add('$path.$key must be a non-empty string.');
      return;
    }
    if (pattern != null && !pattern.hasMatch(value)) {
      errors.add('$path.$key "$value" must match: $patternHint.');
    }
  }

  static void _checkConstraint(
    Map<dynamic, dynamic> map,
    String key,
    String path,
    List<String> errors, {
    required bool required,
  }) {
    final value = map[key];
    if (value == null) {
      if (required) {
        errors.add('$path.$key is required.');
      }
      return;
    }
    if (value is! String || value.isEmpty) {
      errors.add('$path.$key must be a non-empty string.');
      return;
    }
    final constraint = VersionConstraint.parse(value);
    if (constraint is UnsupportedConstraint) {
      errors.add('$path.$key "$value" is not a recognised version range.');
    }
  }
}
