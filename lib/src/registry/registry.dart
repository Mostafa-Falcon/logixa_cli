import 'dart:convert';
import 'dart:io';

import 'package:logixa_cli/src/environment/version.dart';
import 'package:logixa_cli/src/registry/registry_data.dart';
import 'package:logixa_cli/src/registry/registry_validator.dart';

/// The kind of host project a capability is relevant to.
enum HostPlatform {
  /// A pure Dart package, CLI or standalone Dart server.
  dart,

  /// A Flutter application, plugin or Flutter package.
  flutter,

  /// Legacy registry value kept for backward-compatible JSON parsing.
  ///
  /// It described a package that needs a backend, which is a runtime
  /// requirement (`requiresBackend`) and not a package platform: a Flutter
  /// package such as `logixa_db_sync` still cannot be resolved in a pure Dart
  /// project. New registry entries must not use it; the validator rejects it.
  @Deprecated(
    'Backend is a runtime requirement, not a host platform; use the '
    'requiresBackend flag instead.',
  )
  backend,
}

/// Parses [HostPlatform] names coming from embedded JSON.
HostPlatform? platformFromName(String name) => switch (name) {
  'dart' => HostPlatform.dart,
  'flutter' => HostPlatform.flutter,
  'backend' => HostPlatform.backend,
  _ => null,
};

/// Static description of one Logixa package.
///
/// The registry never stores published versions: Pub.dev is the source of
/// truth for that. It stores identity, capabilities, environment ranges, and
/// the compatibility matrix the CLI uses to make decisions.
class PackageDescriptor {
  /// Creates a descriptor.
  const PackageDescriptor({
    required this.id,
    required this.packageName,
    required this.title,
    required this.description,
    required this.repository,
    required this.platforms,
    required this.capabilities,
    required this.dartConstraint,
    required this.flutterConstraint,
    required this.requiresBackend,
    required this.optional,
  });

  /// Short CLI identifier (e.g. `design-system`).
  final String id;

  /// Package name on pub.dev (e.g. `logixa_design_system`).
  final String packageName;

  /// Human title.
  final String title;

  /// One-line description.
  final String description;

  /// `owner/repo` on GitHub.
  final String repository;

  /// Host platforms this package targets.
  final Set<HostPlatform> platforms;

  /// Capability tags used to recommend packages for a project.
  final Set<String> capabilities;

  /// Dart SDK constraint from `pubspec.yaml` `environment:`.
  final String dartConstraint;

  /// Flutter SDK constraint, or `null` for a pure Dart package.
  final String? flutterConstraint;

  /// Whether a backend / sync provider is required at runtime.
  final bool requiresBackend;

  /// Logixa packages are always optional additions to a project.
  final bool optional;

  /// Whether this package works in a pure Dart (non-Flutter) project.
  bool get supportsDart => platforms.contains(HostPlatform.dart);

  /// Whether this package works in a Flutter project.
  bool get supportsFlutter => platforms.contains(HostPlatform.flutter);
}

/// One row of the Compatibility Matrix: what a package can run in and needs.
class CompatibilityRow {
  /// Creates a compatibility row.
  const CompatibilityRow({
    required this.descriptor,
    required this.pureDart,
    required this.flutter,
    required this.needsBackend,
  });

  /// The package description.
  final PackageDescriptor descriptor;

  /// Whether the package runs in a pure Dart project.
  final bool pureDart;

  /// Whether the package runs in a Flutter project.
  final bool flutter;

  /// Whether the package needs a backend / sync provider.
  final bool needsBackend;

  /// Machine-readable matrix entry for JSON output.
  Map<String, Object?> toJson() => {
    'id': descriptor.id,
    'package': descriptor.packageName,
    'pureDart': pureDart,
    'flutter': flutter,
    'needsBackend': needsBackend,
    'dart': descriptor.dartConstraint,
    'flutterConstraint': descriptor.flutterConstraint,
  };
}

/// The Logixa registry: packages, ecosystem metadata, and the Compatibility
/// Matrix derived from them.
class LogixaRegistry {
  /// Creates a registry from parsed package descriptors.
  LogixaRegistry({
    required this.schemaVersion,
    required this.source,
    required this.packages,
    required this.ecosystem,
  });

  /// Parses the embedded registry snapshot shipped with the CLI.
  factory LogixaRegistry.embedded() {
    final decoded = jsonDecode(_embeddedJson);
    return LogixaRegistry.fromJson(decoded);
  }

  /// Parses a registry JSON document from [file].
  ///
  /// Throws [RegistryFormatException] when the file is not valid JSON or does
  /// not match the schema, so a broken registry never turns into a null
  /// dereference deep inside a command.
  factory LogixaRegistry.fromFile(File file) {
    final Object? decoded;
    try {
      decoded = jsonDecode(file.readAsStringSync());
    } on FormatException catch (error) {
      throw RegistryFormatException(r'$', 'Invalid JSON: ${error.message}');
    }
    return LogixaRegistry.fromJson(decoded);
  }

  /// Parses and validates an already-decoded registry JSON document.
  ///
  /// The whole document is validated up front; any violation raises a
  /// [RegistryFormatException] naming the offending path.
  factory LogixaRegistry.fromJson(Object? json) {
    RegistryValidator.requireValid(json);
    final map = json! as Map<String, dynamic>;
    final rawPackages = map['packages'] as List<dynamic>;
    final packages = rawPackages
        .cast<Map<String, dynamic>>()
        .map(_parsePackage)
        .toList(growable: false);
    final ecosystem = map['ecosystem'];
    return LogixaRegistry(
      schemaVersion: map['schemaVersion'] as int,
      source: map['source'] as String,
      packages: packages,
      ecosystem: ecosystem == null
          ? const EcosystemInfo.empty()
          : _parseEcosystem(ecosystem as Map<String, dynamic>),
    );
  }

  static const String _embeddedJson = embeddedRegistryJson;

  /// Registry schema version.
  final int schemaVersion;

  /// Where this registry snapshot came from (`embedded`, `file:<path>`...).
  final String source;

  /// All packages in the registry.
  final List<PackageDescriptor> packages;

  /// Ecosystem metadata (guide repository, role, publication policy).
  final EcosystemInfo ecosystem;

  /// Finds a package by short id (`design-system`) or pub package name.
  PackageDescriptor? findPackage(String query) {
    final normalized = query.trim().toLowerCase().replaceAll('_', '-');
    for (final package in packages) {
      if (package.id == normalized ||
          package.packageName.toLowerCase() ==
              normalized.replaceAll('-', '_')) {
        return package;
      }
    }
    return null;
  }

  /// Builds the Compatibility Matrix used for recommendations and checks.
  List<CompatibilityRow> get compatibilityMatrix => packages
      .map(
        (package) => CompatibilityRow(
          descriptor: package,
          pureDart: package.supportsDart,
          flutter: package.supportsFlutter,
          needsBackend: package.requiresBackend,
        ),
      )
      .toList(growable: false);

  /// Packages compatible with [host] platform and the given SDK constraints.
  List<PackageDescriptor> compatibleWith({
    required HostPlatform host,
    ToolVersion? dart,
    ToolVersion? flutter,
  }) {
    return packages
        .where((package) {
          final platformOk = switch (host) {
            HostPlatform.dart => package.supportsDart,
            HostPlatform.flutter => package.supportsFlutter,
            // The legacy backend value is parsed for old JSON documents;
            // new registries express the need with requiresBackend instead.
            // ignore: deprecated_member_use
            HostPlatform.backend => package.requiresBackend,
          };
          if (!platformOk) return false;
          if (dart != null &&
              !VersionConstraint.parse(package.dartConstraint).allows(dart)) {
            return false;
          }
          final flutterConstraint = package.flutterConstraint;
          if (flutter != null &&
              flutterConstraint != null &&
              !VersionConstraint.parse(flutterConstraint).allows(flutter)) {
            return false;
          }
          return true;
        })
        .toList(growable: false);
  }

  static PackageDescriptor _parsePackage(Map<String, dynamic> json) {
    // Shapes are guaranteed by RegistryValidator.requireValid before this
    // runs, so the casts here are safe by construction.
    final environment = json['environment'] as Map<String, dynamic>;
    final platforms = (json['platforms'] as List<dynamic>)
        .cast<String>()
        .map(platformFromName)
        .whereType<HostPlatform>()
        .toSet();
    final capabilities = (json['capabilities'] as List<dynamic>)
        .cast<String>()
        .toSet();
    return PackageDescriptor(
      id: json['id'] as String,
      packageName: json['packageName'] as String,
      title: json['title'] as String,
      description: json['description'] as String,
      repository: json['repository'] as String,
      platforms: platforms,
      capabilities: capabilities,
      dartConstraint: environment['dart'] as String,
      flutterConstraint: environment['flutter'] as String?,
      requiresBackend: json['requiresBackend'] as bool,
      optional: json['optional'] as bool,
    );
  }

  static EcosystemInfo _parseEcosystem(Map<String, dynamic> json) {
    return EcosystemInfo(
      packageName: json['packageName'] as String? ?? 'logixa_ecosystem',
      repository: json['repository'] as String? ?? '',
      role: json['role'] as String? ?? '',
      publishToPubDev: json['publishToPubDev'] as bool? ?? false,
    );
  }
}

/// Ecosystem repository metadata: the guide is a reference, not a dependency.
class EcosystemInfo {
  /// Creates ecosystem info.
  const EcosystemInfo({
    required this.packageName,
    required this.repository,
    required this.role,
    required this.publishToPubDev,
  });

  /// Empty placeholder used when the registry has no ecosystem block.
  const EcosystemInfo.empty()
    : packageName = 'logixa_ecosystem',
      repository = '',
      role = '',
      publishToPubDev = false;

  /// Package name of the guide.
  final String packageName;

  /// `owner/repo` on GitHub.
  final String repository;

  /// Short explanation of the ecosystem repository role.
  final String role;

  /// Whether the guide is published on pub.dev (it should not be).
  final bool publishToPubDev;
}
