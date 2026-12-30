import 'package:logixa_cli/logixa_cli.dart';
import 'package:test/test.dart';

/// Minimal valid registry document used as the base for mutation tests.
Map<String, Object?> validRegistry() => <String, Object?>{
  'schemaVersion': 1,
  'source': 'embedded',
  'packages': <Object?>[
    <String, Object?>{
      'id': 'math',
      'packageName': 'logixa_math',
      'title': 'Logixa Math',
      'description': 'Pure Dart math.',
      'repository': 'Mostafa-Falcon/logixa_math',
      'platforms': <String>['dart'],
      'capabilities': <String>['math'],
      'environment': <String, Object?>{'dart': '^3.13.0'},
      'requiresBackend': false,
      'optional': true,
    },
  ],
};

/// First package entry as a mutable map.
Map<String, Object?> firstPackage(Map<String, Object?> json) =>
    (json['packages']! as List<Object?>).first! as Map<String, Object?>;

List<String> errorsFor(Map<String, Object?> json) =>
    RegistryValidator.validate(json);

void main() {
  group('registry schema validation', () {
    test('the embedded registry is valid', () {
      expect(LogixaRegistry.embedded().packages, isNotEmpty);
    });

    test('a valid minimal document parses', () {
      final registry = LogixaRegistry.fromJson(validRegistry());
      expect(registry.packages.single.packageName, 'logixa_math');
    });

    test('a wrong schema version is rejected with the path', () {
      final json = validRegistry()..['schemaVersion'] = 2;
      expect(
        () => LogixaRegistry.fromJson(json),
        throwsA(
          isA<RegistryFormatException>().having(
            (error) => error.message,
            'message',
            contains(r'$.schemaVersion'),
          ),
        ),
      );
    });

    test('a missing package field names the exact package', () {
      final json = validRegistry();
      firstPackage(json).remove('title');
      expect(
        () => LogixaRegistry.fromJson(json),
        throwsA(
          isA<RegistryFormatException>().having(
            (error) => error.message,
            'message',
            allOf(contains(r'$.packages[0]'), contains('title')),
          ),
        ),
      );
    });

    test('a bad package name pattern is rejected', () {
      final json = validRegistry();
      firstPackage(json)['packageName'] = 'not_logixa';
      expect(errorsFor(json).join('\n'), contains('packageName'));
    });

    test('unknown keys are rejected', () {
      final json = validRegistry();
      firstPackage(json)['version'] = '1.0.0';
      expect(errorsFor(json).join('\n'), contains('version'));
    });

    test('duplicate package ids are rejected', () {
      final json = validRegistry();
      final duplicate = Map<String, Object?>.from(firstPackage(json));
      (json['packages']! as List<Object?>).add(duplicate);
      expect(errorsFor(json).join('\n'), contains('duplicates'));
    });

    test('an unknown platform value is rejected', () {
      final json = validRegistry();
      firstPackage(json)['platforms'] = <String>['web'];
      expect(errorsFor(json).join('\n'), contains('platforms'));
    });

    test('rejects "backend" as a platform (it is not a host platform)', () {
      final json = validRegistry();
      firstPackage(json)['platforms'] = <String>['flutter', 'backend'];
      final errors = errorsFor(json).join('\n');
      expect(errors, contains('backend'));
      expect(errors, contains('requiresBackend'));
    });

    test('an invalid version range is rejected', () {
      final json = validRegistry();
      (firstPackage(json)['environment']! as Map<String, Object?>)['dart'] =
          'not a range';
      expect(errorsFor(json).join('\n'), contains('environment.dart'));
    });

    test('ecosystem cannot be published to pub.dev', () {
      final json = validRegistry()
        ..['ecosystem'] = <String, Object?>{'publishToPubDev': true};
      expect(errorsFor(json).join('\n'), contains('publishToPubDev'));
    });
  });
}
