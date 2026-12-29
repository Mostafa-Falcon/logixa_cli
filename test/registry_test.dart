import 'dart:convert';
import 'dart:io';

import 'package:logixa_cli/logixa_cli.dart';
import 'package:logixa_cli/src/registry/registry_data.dart';
import 'package:test/test.dart';

/// Guards the registry policy documented in `lib/src/registry/README.md`:
/// `registry.json` is the single source and the embedded snapshot must match
/// it byte for byte.
void main() {
  test('embedded registry matches registry.json content', () {
    // Normalize the on-disk newlines: Windows checkouts with
    // core.autocrlf=true turn LF into CRLF, while the embedded Dart string
    // always uses LF. Compare the JSON content so the guard stays portable.
    final disk = File('registry.json')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    expect(embeddedRegistryJson, disk);
    expect(embeddedRegistryJson, isNot(contains('\r')));
  });

  test('registry.json is valid JSON with schemaVersion 1', () {
    final decoded = jsonDecode(
      File('registry.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(decoded['schemaVersion'], 1);
    expect(decoded['packages'] as List<dynamic>, hasLength(5));
    final ecosystem = decoded['ecosystem'] as Map<String, dynamic>;
    expect(ecosystem['publishToPubDev'], isFalse);
  });

  test('embedded registry exposes five packages with unique ids', () {
    final registry = LogixaRegistry.embedded();
    expect(registry.schemaVersion, 1);
    expect(registry.packages, hasLength(5));
    expect(
      registry.packages.map((package) => package.id).toSet(),
      hasLength(5),
    );
    expect(registry.ecosystem.packageName, 'logixa_ecosystem');
    expect(registry.ecosystem.publishToPubDev, isFalse);
  });

  test('no package stores a published version or a mutable source', () {
    final decoded = jsonDecode(
      File('registry.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    for (final raw in decoded['packages'] as List<dynamic>) {
      final package = raw as Map<String, dynamic>;
      expect(
        package.keys,
        isNot(contains('version')),
        reason: '${package['id']} must not store a published version',
      );
      expect(
        package.keys,
        isNot(contains('versions')),
        reason: '${package['id']} must not store published versions',
      );
      expect(
        package.keys,
        isNot(anyOf(contains('scripts'), contains('tokens'))),
        reason: '${package['id']} must not carry executable content',
      );
    }
  });

  test('findPackage resolves both short ids and pub package names', () {
    final registry = LogixaRegistry.embedded();
    expect(
      registry.findPackage('design-system')?.packageName,
      'logixa_design_system',
    );
    expect(registry.findPackage('logixa_state')?.id, 'state');
    expect(registry.findPackage('unknown'), isNull);
  });
}
