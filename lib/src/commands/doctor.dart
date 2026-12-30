import 'package:logixa_cli/src/commands/doctor_report.dart';
import 'package:logixa_cli/src/core/command.dart';
import 'package:logixa_cli/src/core/context.dart';
import 'package:logixa_cli/src/core/exit_codes.dart';
import 'package:logixa_cli/src/environment/environment.dart';
import 'package:logixa_cli/src/environment/version.dart';
import 'package:logixa_cli/src/registry/registry.dart';

/// Result of evaluating one package against the host environment.
class CompatibilityVerdict {
  /// Creates a compatibility verdict.
  const CompatibilityVerdict({
    required this.descriptor,
    required this.status,
    required this.reasons,
  });

  /// The package being evaluated.
  final PackageDescriptor descriptor;

  /// Overall verdict.
  final CompatibilityStatus status;

  /// Human-readable reasons behind the verdict.
  final List<String> reasons;

  /// Whether the package can be added to the current project.
  bool get isCompatible => status == CompatibilityStatus.compatible;
}

/// Outcome of evaluating a package in the current environment.
enum CompatibilityStatus {
  /// The package can be used in this project.
  compatible,

  /// The package is usable but needs setup (e.g. backend configuration).
  needsSetup,

  /// The package cannot be used in this project as configured.
  incompatible,
}

/// Evaluates registry packages against a [HostEnvironment].
class CompatibilityEngine {
  /// Creates an engine bound to a [registry].
  const CompatibilityEngine(this.registry);

  /// The registry whose packages are evaluated.
  final LogixaRegistry registry;

  /// Evaluates [descriptor] against the environment snapshot.
  ///
  /// Two independent layers are checked:
  /// 1. **Host** — the installed SDKs and the project shape. A mismatch here
  ///    blocks the package until the toolchain or project shape changes.
  /// 2. **Project** — the project's own `environment:` constraints. A
  ///    non-overlapping range does not block at runtime (the installed SDK is
  ///    checked separately) but `pub get` will refuse to resolve, so it is
  ///    reported as `needsSetup` with the exact range to widen.
  CompatibilityVerdict evaluate(
    PackageDescriptor descriptor,
    HostEnvironment environment,
  ) {
    final blocking = <String>[];
    final notes = <String>[];

    // 1. Project shape: a pure Dart package cannot use a Flutter-only package.
    final kind = environment.projectKind;
    if (kind == ProjectKind.dartPackage && !descriptor.supportsDart) {
      blocking.add('Requires Flutter, but this is a pure Dart package.');
    }

    // 2. Installed Dart SDK against the package's declared range.
    final dart = environment.dart;
    if (dart != null &&
        !VersionConstraint.parse(descriptor.dartConstraint).allows(dart)) {
      blocking.add(
        'Requires Dart ${descriptor.dartConstraint}; installed is $dart.',
      );
    }

    // 3. Installed Flutter SDK against the package's declared range. A package
    //    with a Flutter constraint needs the Flutter SDK regardless of how
    //    the project is shaped.
    final flutterConstraint = descriptor.flutterConstraint;
    if (flutterConstraint != null) {
      final flutter = environment.flutter;
      if (flutter == null) {
        if (kind == ProjectKind.flutterApp ||
            kind == ProjectKind.flutterPlugin) {
          blocking.add(
            'Requires Flutter $flutterConstraint; Flutter is not installed.',
          );
        }
      } else if (!VersionConstraint.parse(flutterConstraint).allows(flutter)) {
        blocking.add(
          'Requires Flutter $flutterConstraint; installed is $flutter.',
        );
      }
    }

    // 4. The project's own declared ranges. A project range that does not
    //    overlap the package range can never be satisfied by `pub get`,
    //    regardless of which SDK happens to be installed; surface it as a
    //    setup step naming the field to widen.
    final projectSdk = environment.projectSdkConstraint;
    final dartConstraint = descriptor.dartConstraint;
    if (projectSdk != null) {
      final overlap = PubRanges.overlap(projectSdk, dartConstraint);
      if (overlap == false) {
        notes.add(
          'Project declares Dart $projectSdk, which does not overlap the '
          'package range $dartConstraint; widen `environment.sdk` in '
          'pubspec.yaml to include it.',
        );
      }
    }
    final projectFlutter = environment.projectFlutterConstraint;
    if (projectFlutter != null &&
        flutterConstraint != null &&
        environment.flutter != null &&
        PubRanges.overlap(projectFlutter, flutterConstraint) == false) {
      notes.add(
        'Project declares Flutter $projectFlutter, which does not overlap the '
        'package range $flutterConstraint; widen `environment.flutter` in '
        'pubspec.yaml.',
      );
    }

    // 5. Backend requirement is a setup note, never a hard failure.
    if (descriptor.requiresBackend) {
      notes.add(
        'Needs a configured backend / sync provider before first sync.',
      );
    }

    final status = blocking.isNotEmpty
        ? CompatibilityStatus.incompatible
        : (notes.isNotEmpty
              ? CompatibilityStatus.needsSetup
              : CompatibilityStatus.compatible);
    return CompatibilityVerdict(
      descriptor: descriptor,
      status: status,
      reasons: [...blocking, ...notes],
    );
  }
}

/// Range arithmetic over the pub constraint syntax the CLI understands.
abstract final class PubRanges {
  /// Whether [a] and [b] can both be satisfied by at least one version.
  ///
  /// Returns `null` when either expression is not understood, so callers
  /// never produce a false warning for syntax they cannot evaluate.
  static bool? overlap(String a, String b) {
    final boundA = _RangeBound.parse(a);
    final boundB = _RangeBound.parse(b);
    if (boundA == null || boundB == null) return null;
    return _lowerFitsUpper(boundA.lower, boundB.upper) &&
        _lowerFitsUpper(boundB.lower, boundA.upper);
  }

  static bool _lowerFitsUpper(_BoundPoint lower, _BoundPoint? upper) {
    if (upper == null) return true;
    final comparison = lower.version.compareTo(upper.version);
    return comparison < 0 ||
        (comparison == 0 && lower.inclusive && upper.inclusive);
  }
}

class _BoundPoint {
  const _BoundPoint(this.version, {required this.inclusive});

  final ToolVersion version;
  final bool inclusive;
}

class _RangeBound {
  const _RangeBound({required this.lower, required this.upper});

  final _BoundPoint lower;
  final _BoundPoint? upper;

  /// Parses the subset of pub constraint syntax the CLI understands into a
  /// half-open interval. Returns `null` for unsupported expressions.
  static _RangeBound? parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split(RegExp(r'\s+'));
    _BoundPoint? lower;
    _BoundPoint? upper;
    var recognised = false;
    for (final part in parts) {
      if (part.startsWith('^')) {
        final min = ToolVersion.tryParse(part.substring(1));
        if (min == null) return null;
        recognised = true;
        lower = _BoundPoint(min, inclusive: true);
        upper = _BoundPoint(_caretUpperBound(min), inclusive: false);
        continue;
      }
      for (final prefix in const ['>=', '>', '<=', '<']) {
        if (part.startsWith(prefix)) {
          final version = ToolVersion.tryParse(part.substring(prefix.length));
          if (version == null) return null;
          recognised = true;
          switch (prefix) {
            case '>=':
              if (lower == null || version.compareTo(lower.version) > 0) {
                lower = _BoundPoint(version, inclusive: true);
              }
            case '>':
              if (lower == null || version.compareTo(lower.version) >= 0) {
                lower = _BoundPoint(version, inclusive: false);
              }
            case '<=':
              if (upper == null || version.compareTo(upper.version) < 0) {
                upper = _BoundPoint(version, inclusive: true);
              }
            case '<':
              if (upper == null || version.compareTo(upper.version) <= 0) {
                upper = _BoundPoint(version, inclusive: false);
              }
          }
          break;
        }
      }
    }
    if (!recognised) {
      final exact = ToolVersion.tryParse(trimmed);
      if (exact == null) return null;
      return _RangeBound(
        lower: _BoundPoint(exact, inclusive: true),
        upper: _BoundPoint(exact, inclusive: true),
      );
    }
    lower ??= const _BoundPoint(ToolVersion(0, 0, 0), inclusive: true);
    return _RangeBound(lower: lower, upper: upper);
  }

  static ToolVersion _caretUpperBound(ToolVersion minimum) {
    if (minimum.major > 0) return ToolVersion(minimum.major + 1, 0, 0);
    if (minimum.minor > 0) return ToolVersion(0, minimum.minor + 1, 0);
    return ToolVersion(0, 0, minimum.patch + 1);
  }
}

/// One package's compatibility outcome, flattened for reporting.
class PackageCompatibility {
  /// Creates a package compatibility entry.
  const PackageCompatibility({
    required this.descriptor,
    required this.status,
    required this.reasons,
    required this.installCommand,
  });

  /// Builds an entry from an engine [verdict].
  factory PackageCompatibility.fromVerdict(CompatibilityVerdict verdict) {
    return PackageCompatibility(
      descriptor: verdict.descriptor,
      status: verdict.status,
      reasons: List.unmodifiable(verdict.reasons),
      installCommand: 'dart pub add ${verdict.descriptor.packageName}',
    );
  }

  /// The evaluated package.
  final PackageDescriptor descriptor;

  /// Final verdict.
  final CompatibilityStatus status;

  /// Why the package got this verdict.
  final List<String> reasons;

  /// Command that adds the package to the project.
  final String installCommand;

  /// Whether the package can be added as-is.
  bool get isCompatible => status == CompatibilityStatus.compatible;

  /// Machine-readable JSON object.
  Map<String, Object?> toJson() => {
    'id': descriptor.id,
    'package': descriptor.packageName,
    'status': status.name,
    'reasons': reasons,
    'install': installCommand,
  };
}

/// Checks the working directory and environment for Logixa readiness.
///
/// The command is deliberately tolerant: it reports missing tools and
/// non-Logixa projects as data, and exits with `ExitCodes.success` unless a
/// fatal environment problem prevents meaningful diagnosis.
class DoctorCommand extends CliCommand {
  /// Creates the doctor command.
  const DoctorCommand();

  @override
  String get name => 'doctor';

  @override
  String get description =>
      'Check the Dart/Flutter environment and the current project for Logixa '
      'readiness. Works even when the project uses no Logixa library.';

  /// Builds a structured diagnosis; printing is the caller's responsibility.
  DoctorReport diagnose(CliContext context) {
    final environment = context.environment;
    final details = environment.toolDetails;
    final engine = CompatibilityEngine(context.registry);
    final checks = <DoctorCheck>[];
    final fixes = <String>[];

    void addCheck(String checkName, String status, String detail) {
      checks.add(DoctorCheck(name: checkName, status: status, detail: detail));
    }

    // --- Toolchain checks -------------------------------------------------
    final dart = environment.dart;
    if (dart != null) {
      addCheck('dart-sdk', 'pass', 'Dart $dart');
    } else {
      final problem =
          details.dart?.problem ?? 'Dart SDK was not found on PATH.';
      addCheck('dart-sdk', 'fail', problem);
      fixes.add('Install the Dart SDK and put `dart` on PATH.');
    }

    final needsFlutter = environment.isFlutterProject;
    final flutter = environment.flutter;
    if (flutter != null) {
      addCheck('flutter-sdk', 'pass', 'Flutter $flutter');
    } else if (needsFlutter) {
      final problem =
          details.flutter?.problem ??
          'Flutter project detected, but the Flutter SDK is not installed.';
      addCheck('flutter-sdk', 'fail', problem);
      fixes.add(
        'Install Flutter from https://docs.flutter.dev/get-started/install.',
      );
    } else {
      addCheck(
        'flutter-sdk',
        'skip',
        details.flutter?.problem ??
            'Not installed (not required for a pure Dart project).',
      );
    }

    // --- Project checks ---------------------------------------------------
    addCheck(
      'project',
      environment.projectKind != ProjectKind.none ? 'pass' : 'warn',
      environment.projectKind == ProjectKind.none
          ? 'No pubspec.yaml found: run inside a Dart or Flutter project.'
          : '${environment.projectKindLabel}: '
                '${environment.projectName ?? 'unnamed'}.',
    );

    // Declared SDK ranges: does the installed toolchain satisfy them?
    final projectSdk = environment.projectSdkConstraint;
    if (projectSdk != null && dart != null) {
      final ok = VersionConstraint.parse(projectSdk).allows(dart);
      addCheck(
        'project-dart-constraint',
        ok ? 'pass' : 'warn',
        ok
            ? 'Project declares Dart $projectSdk; installed $dart satisfies it.'
            : 'Project declares Dart $projectSdk, but the installed Dart is $dart.',
      );
      if (!ok) {
        fixes.add(
          'Update `environment.sdk` in pubspec.yaml to include Dart $dart, '
          'or install a Dart SDK matching $projectSdk.',
        );
      }
    }
    final projectFlutter = environment.projectFlutterConstraint;
    if (projectFlutter != null && flutter != null) {
      final ok = VersionConstraint.parse(projectFlutter).allows(flutter);
      addCheck(
        'project-flutter-constraint',
        ok ? 'pass' : 'warn',
        ok
            ? 'Project declares Flutter $projectFlutter; installed $flutter '
                  'satisfies it.'
            : 'Project declares Flutter $projectFlutter, but the installed '
                  'Flutter is $flutter.',
      );
      if (!ok) {
        fixes.add(
          'Update `environment.flutter` in pubspec.yaml to include Flutter '
          '$flutter, or install a Flutter SDK matching $projectFlutter.',
        );
      }
    }

    // Logixa packages are always optional.
    final logixaPackages = environment.projectDependencies.toList()..sort();
    addCheck(
      'logixa-libraries',
      logixaPackages.isEmpty ? 'skip' : 'pass',
      logixaPackages.isEmpty
          ? 'No Logixa packages in this project; they remain optional.'
          : 'Using: ${logixaPackages.join(', ')}.',
    );

    // --- Compatibility Matrix --------------------------------------------
    final packages = <PackageCompatibility>[];
    var compatible = 0;
    var setup = 0;
    var incompatible = 0;
    for (final row in context.registry.compatibilityMatrix) {
      final entry = PackageCompatibility.fromVerdict(
        engine.evaluate(row.descriptor, environment),
      );
      packages.add(entry);
      switch (entry.status) {
        case CompatibilityStatus.compatible:
          compatible++;
        case CompatibilityStatus.needsSetup:
          setup++;
        case CompatibilityStatus.incompatible:
          incompatible++;
      }
    }
    final usingPackages = logixaPackages.toSet();
    final recommendations = [
      for (final entry in packages)
        if (entry.isCompatible &&
            !usingPackages.contains(entry.descriptor.packageName))
          entry.descriptor.packageName,
    ];

    // The CLI can diagnose any environment; failing means Dart is unusable.
    final exitCode = dart != null ? ExitCodes.success : ExitCodes.unavailable;

    return DoctorReport(
      environment: {
        'os': environment.operatingSystem,
        'dart': environment.dartVersion,
        'flutter': environment.flutterVersion,
        if (details.dart?.problem != null) 'dartProblem': details.dart!.problem,
        if (details.flutter?.problem != null)
          'flutterProblem': details.flutter!.problem,
      },
      projectKind: environment.projectKind.name,
      projectName: environment.projectName,
      projectDependencies: logixaPackages,
      checks: checks,
      packages: packages,
      compatibleCount: compatible,
      setupCount: setup,
      incompatibleCount: incompatible,
      totalPackages: context.registry.packages.length,
      recommendations: recommendations,
      fixes: fixes,
      exitCode: exitCode,
    );
  }

  @override
  Future<CommandResult> run(CliContext context, List<String> arguments) async {
    final report = diagnose(context);
    if (context.settings.json) {
      context.output.json(report.toJson(name));
    } else {
      printDoctorReport(report, context.output);
    }
    return CommandResult(exitCode: report.exitCode);
  }
}

/// Returns the working directory path exposed by a [WorkingDirectoryProvider].
String resolveWorkingDirectory(WorkingDirectoryProvider provider) =>
    provider.current.path;
