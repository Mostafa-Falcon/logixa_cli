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
  /// Three layers are checked:
  /// 1. **Host** — the installed SDKs and the project shape. A mismatch here
  ///    blocks the package until the toolchain or project shape changes.
  /// 2. **Project** — the project's own `environment:` constraints. A
  ///    non-overlapping range is a hard block for `pub get`: the resolver
  ///    cannot satisfy both ranges, so the package is reported as
  ///    `incompatible` (not `needsSetup`) with the exact field to widen.
  /// 3. **Package shape** — a package that requires Flutter cannot be added
  ///    to a project without the Flutter SDK, even when the detected project
  ///    kind says nothing about Flutter (for example an unreadable pubspec).
  CompatibilityVerdict evaluate(
    PackageDescriptor descriptor,
    HostEnvironment environment,
  ) {
    final blocking = <String>[];
    final notes = <String>[];

    // 1. Project shape: a pure Dart package cannot use a Flutter-only package.
    //    An unsupported pubspec (kind == none) is handled after the range
    //    checks below: we still report SDK mismatches for it, then block on
    //    the missing project instead of guessing a shape.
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

    // 3. Installed Flutter SDK against the package's declared range. A Flutter
    //    package (one with an `environment.flutter` constraint) cannot run
    //    without the Flutter SDK regardless of how the project is shaped;
    //    the only exception is a pure Dart package, already blocked above.
    //    Flutter is probed through the process runner even when no `flutter`
    //    executable is available, so an absent SDK is reported precisely.
    final flutterConstraint = descriptor.flutterConstraint;
    if (flutterConstraint != null &&
        kind != ProjectKind.dartPackage &&
        kind != ProjectKind.none) {
      final flutter = environment.flutter;
      if (flutter == null) {
        blocking.add(
          'Requires Flutter $flutterConstraint; Flutter is not installed.',
        );
      } else if (!VersionConstraint.parse(flutterConstraint).allows(flutter)) {
        blocking.add(
          'Requires Flutter $flutterConstraint; installed is $flutter.',
        );
      }
    }

    // 4. The project's own declared ranges. A project range that does not
    //    overlap the package range can never be satisfied by `pub get`,
    //    regardless of which SDK happens to be installed, so it blocks.
    //    Ranges that cannot be parsed are surfaced as a manual review note.
    final projectSdk = environment.projectSdkConstraint;
    final dartConstraint = descriptor.dartConstraint;
    if (projectSdk != null) {
      final overlap = PubRanges.overlap(projectSdk, dartConstraint);
      if (overlap == false) {
        blocking.add(
          'Project declares Dart $projectSdk, which does not overlap the '
          'package range $dartConstraint; `pub get` cannot resolve. Widen '
          '`environment.sdk` in pubspec.yaml to include it.',
        );
      } else if (overlap == null) {
        notes.add(
          'Project Dart range "$projectSdk" could not be compared with the '
          'package range $dartConstraint; review `environment.sdk` manually.',
        );
      }
    }
    final projectFlutter = environment.projectFlutterConstraint;
    if (projectFlutter != null &&
        flutterConstraint != null &&
        environment.flutter != null) {
      final overlap = PubRanges.overlap(projectFlutter, flutterConstraint);
      if (overlap == false) {
        blocking.add(
          'Project declares Flutter $projectFlutter, which does not overlap '
          'the package range $flutterConstraint; `pub get` cannot resolve. '
          'Widen `environment.flutter` in pubspec.yaml.',
        );
      } else if (overlap == null) {
        notes.add(
          'Project Flutter range "$projectFlutter" could not be compared '
          'with the package range $flutterConstraint; review '
          '`environment.flutter` manually.',
        );
      }
    }

    // 5. Backend requirement is a setup note, never a hard failure.
    //    A Flutter package that needs a backend is still a Flutter-only
    //    dependency; the note only explains the extra runtime setup.
    if (descriptor.requiresBackend) {
      notes.add(
        'Needs a configured backend / sync provider before first sync.',
      );
    }

    // 6. No recognisable project: every package is blocked because the
    //    project shape (and therefore platform support) cannot be verified.
    if (kind == ProjectKind.none) {
      blocking.add(
        'No pubspec.yaml found: run inside a Dart or Flutter project before '
        'adding Logixa packages.',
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

  /// Whether [constraint] can be satisfied by at least one version.
  ///
  /// Returns `null` for expressions the range parser does not understand.
  static bool? isSatisfiable(String constraint) {
    final bound = _RangeBound.parse(constraint);
    if (bound == null) return null;
    return _lowerFitsUpper(bound.lower, bound.upper);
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
      // A caret range must be the whole expression; mixing it with extra
      // tokens (for example `^3.13.0 || ^3.12.0`) is not a single interval
      // and must not be silently reduced to its first token.
      if (part.startsWith('^')) {
        if (trimmed != part) return null;
        final min = ToolVersion.tryParse(part.substring(1));
        if (min == null) return null;
        recognised = true;
        lower = _BoundPoint(min, inclusive: true);
        upper = _BoundPoint(_caretUpperBound(min), inclusive: false);
        continue;
      }
      var consumed = false;
      for (final prefix in const ['>=', '>', '<=', '<']) {
        if (part.startsWith(prefix)) {
          final version = ToolVersion.tryParse(part.substring(prefix.length));
          if (version == null) return null;
          recognised = true;
          consumed = true;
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
      // Any token that is neither a bound nor an exact version means the
      // expression is outside the subset this parser understands.
      if (!consumed && ToolVersion.tryParse(part) == null) return null;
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
    // The matrix is evaluated before the SDK-range checks below so the
    // checks and the per-package verdicts are derived from the same data
    // and can never disagree.
    final engine = CompatibilityEngine(context.registry);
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

    // Every package whose verdict is a hard block gets a named check so the
    // text report and `--json` carry the same per-package detail, not only
    // the counts.
    for (final entry in packages) {
      if (entry.status != CompatibilityStatus.incompatible) continue;
      addCheck(
        'package-${entry.descriptor.id}',
        'fail',
        'Not usable here: ${entry.reasons.join(' ')}',
      );
      fixes.addAll(entry.reasons);
    }

    // --- SDK range checks against the registry ----------------------------
    // A project can declare a Dart/Flutter range that is valid on its own
    // yet excludes packages in the registry (for example `sdk: any` or a
    // narrow lower bound). Report the exact packages that would fail to
    // resolve so the user sees the fix before running `pub get`.
    final blockedBySdkRange = [
      for (final entry in packages)
        if (entry.status == CompatibilityStatus.incompatible &&
            entry.reasons.any((reason) => reason.contains('Widen')))
          entry.descriptor.packageName,
    ];
    if (blockedBySdkRange.isNotEmpty) {
      addCheck(
        'registry-sdk-range',
        'warn',
        'The project SDK range excludes ${blockedBySdkRange.join(', ')}. '
            'Widen `environment.sdk` / `environment.flutter` in pubspec.yaml '
            'to use them.',
      );
    }

    // --- Backend requirement ----------------------------------------------
    final needsBackend = [
      for (final entry in packages)
        if (entry.descriptor.requiresBackend) entry.descriptor.packageName,
    ];
    if (needsBackend.isNotEmpty) {
      addCheck(
        'backend-providers',
        'skip',
        '${needsBackend.join(', ')} need a configured backend / sync '
            'provider (for example Supabase) before first use.',
      );
    }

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
