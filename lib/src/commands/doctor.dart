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
  CompatibilityVerdict evaluate(
    PackageDescriptor descriptor,
    HostEnvironment environment,
  ) {
    final blocking = <String>[];
    final notes = <String>[];

    // 1. Host platform: a pure Dart package cannot use a Flutter-only package.
    if (environment.projectKind == ProjectKind.dartPackage &&
        !descriptor.supportsDart) {
      blocking.add(
        '${descriptor.packageName} needs Flutter, but this is a pure Dart '
        'package.',
      );
    }
    if (environment.projectKind == ProjectKind.flutterApp &&
        !descriptor.supportsFlutter &&
        !descriptor.supportsDart) {
      blocking.add('${descriptor.packageName} does not target Flutter apps.');
    }

    // 2. Dart SDK constraint (the constraint string uses pub syntax).
    final dart = environment.dart;
    if (dart != null) {
      final dartConstraint = VersionConstraint.parse(descriptor.dartConstraint);
      if (!dartConstraint.allows(dart)) {
        blocking.add(
          'Requires Dart ${descriptor.dartConstraint}; current is $dart.',
        );
      }
    }

    // 3. Flutter SDK constraint, checked independently from Dart.
    final flutter = environment.flutter;
    final flutterConstraint = descriptor.flutterConstraint;
    if (flutterConstraint != null &&
        environment.projectKind == ProjectKind.flutterApp) {
      if (flutter == null) {
        blocking.add(
          'Requires Flutter $flutterConstraint; Flutter is not installed.',
        );
      } else if (!VersionConstraint.parse(flutterConstraint).allows(flutter)) {
        blocking.add(
          'Requires Flutter $flutterConstraint; current is $flutter.',
        );
      }
    }

    // 4. Backend requirement is a setup note, never a hard failure.
    if (descriptor.requiresBackend) {
      notes.add(
        'Needs a configured backend / sync provider before first sync.',
      );
    }

    final status = blocking.isNotEmpty
        ? CompatibilityStatus.incompatible
        : (descriptor.requiresBackend
              ? CompatibilityStatus.needsSetup
              : CompatibilityStatus.compatible);
    return CompatibilityVerdict(
      descriptor: descriptor,
      status: status,
      reasons: [...blocking, ...notes],
    );
  }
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
    final engine = CompatibilityEngine(context.registry);
    final checks = <DoctorCheck>[];

    void addCheck(String checkName, String status, String detail) {
      checks.add(DoctorCheck(name: checkName, status: status, detail: detail));
    }

    // Environment checks: Dart is required by the CLI itself; Flutter is
    // only required when the current project is a Flutter app.
    addCheck(
      'dart-sdk',
      environment.dart != null ? 'pass' : 'fail',
      environment.dart != null
          ? 'Dart ${environment.dartVersion}'
          : 'Dart SDK was not found on PATH.',
    );
    final hasFlutterApp = environment.isFlutterProject;
    addCheck(
      'flutter-sdk',
      hasFlutterApp
          ? (environment.flutter != null ? 'pass' : 'fail')
          : (environment.flutter != null ? 'pass' : 'skip'),
      environment.flutter != null
          ? 'Flutter ${environment.flutterVersion}'
          : (hasFlutterApp
                ? 'Flutter app detected, but Flutter SDK is not installed.'
                : 'Not installed (not required for a pure Dart project).'),
    );

    // Project checks.
    addCheck(
      'project',
      environment.projectKind != ProjectKind.none ? 'pass' : 'warn',
      switch (environment.projectKind) {
        ProjectKind.dartPackage =>
          'Pure Dart package: ${environment.projectName ?? 'unknown'}.',
        ProjectKind.flutterApp =>
          'Flutter application: ${environment.projectName ?? 'unknown'}.',
        ProjectKind.none =>
          'No pubspec.yaml found: run inside a Dart or Flutter project.',
      },
    );

    // Logixa packages are always optional.
    final logixaPackages = environment.projectDependencies.toList()..sort();
    addCheck(
      'logixa-libraries',
      logixaPackages.isEmpty ? 'skip' : 'pass',
      logixaPackages.isEmpty
          ? 'No Logixa packages in this project; they remain optional.'
          : 'Using: ${logixaPackages.join(', ')}.',
    );

    // Evaluate every registry package against the host environment.
    var compatible = 0;
    var setup = 0;
    for (final row in context.registry.compatibilityMatrix) {
      final verdict = engine.evaluate(row.descriptor, environment);
      switch (verdict.status) {
        case CompatibilityStatus.compatible:
          compatible++;
        case CompatibilityStatus.needsSetup:
          setup++;
        case CompatibilityStatus.incompatible:
          break;
      }
    }
    final total = context.registry.packages.length;

    // The CLI can diagnose any environment; failing means Dart is unusable.
    final exitCode = environment.dart != null
        ? ExitCodes.success
        : ExitCodes.unavailable;

    return DoctorReport(
      environment: {
        'os': environment.operatingSystem,
        'dart': environment.dartVersion,
        'flutter': environment.flutterVersion,
      },
      projectKind: environment.projectKind.name,
      projectName: environment.projectName,
      projectDependencies: logixaPackages,
      checks: checks,
      compatibleCount: compatible,
      setupCount: setup,
      incompatibleCount: total - compatible - setup,
      totalPackages: total,
      exitCode: exitCode,
    );
  }

  @override
  Future<CommandResult> run(CliContext context, List<String> arguments) async {
    final report = diagnose(context);
    if (context.settings.json) {
      context.output.json(report.toJson(name));
    } else {
      context.output.line('LOGIXA / DOCTOR');
      context.output.line();
      for (final check in report.checks) {
        final status = check.status.toUpperCase().padRight(5);
        context.output.line('[$status] ${check.name}: ${check.detail}');
      }
      context.output
        ..line()
        ..line(
          'Compatibility: ${report.compatibleCount} compatible, '
          '${report.setupCount} need setup, ${report.incompatibleCount} not '
          'applicable to this project.',
        )
        ..line(
          'Result: ${report.count('pass')} passed, ${report.count('warn')} '
          'warnings, ${report.count('fail')} failed.',
        );
    }
    return CommandResult(exitCode: report.exitCode);
  }
}

/// Returns the working directory path exposed by a [WorkingDirectoryProvider].
String resolveWorkingDirectory(WorkingDirectoryProvider provider) =>
    provider.current.path;
