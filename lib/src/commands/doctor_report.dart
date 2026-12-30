import 'dart:io';

import 'package:logixa_cli/src/commands/doctor.dart';
import 'package:logixa_cli/src/core/output.dart';

/// A single check reported by `logixa doctor`.
class DoctorCheck {
  /// Creates a doctor check.
  const DoctorCheck({
    required this.name,
    required this.status,
    required this.detail,
  });

  /// Check identifier (`dart-sdk`, `flutter-sdk`, `project`, ...).
  final String name;

  /// One of `pass`, `warn`, `skip`, `fail`.
  final String status;

  /// Human-readable explanation.
  final String detail;

  /// Machine-readable JSON object.
  Map<String, Object?> toJson() => {
    'name': name,
    'status': status,
    'detail': detail,
  };
}

/// Structured result of a `logixa doctor` run.
///
/// Kept separate from printing so the command stays testable and other
/// commands (future `create`, `add`) can reuse the same diagnosis. All
/// collections are exposed as unmodifiable views: a report is a snapshot of
/// the invocation and must not be mutated by consumers.
class DoctorReport {
  /// Creates a doctor report.
  DoctorReport({
    required Map<String, Object?> environment,
    required this.projectKind,
    required this.projectName,
    required List<String> projectDependencies,
    required List<DoctorCheck> checks,
    required List<PackageCompatibility> packages,
    required this.compatibleCount,
    required this.setupCount,
    required this.incompatibleCount,
    required this.totalPackages,
    required List<String> recommendations,
    required List<String> fixes,
    required this.exitCode,
  }) : environment = Map.unmodifiable(environment),
       projectDependencies = List.unmodifiable(projectDependencies),
       checks = List.unmodifiable(checks),
       packages = List.unmodifiable(packages),
       recommendations = List.unmodifiable(recommendations),
       fixes = List.unmodifiable(fixes);

  /// Host environment summary.
  final Map<String, Object?> environment;

  /// Project kind name (`dartPackage`, `flutterApp`, `flutterPlugin`, `none`).
  final String projectKind;

  /// Project name from `pubspec.yaml`, if any.
  final String? projectName;

  /// Logixa packages already used by the project.
  final List<String> projectDependencies;

  /// All individual checks.
  final List<DoctorCheck> checks;

  /// Per-package compatibility verdicts, in registry order.
  final List<PackageCompatibility> packages;

  /// Number of registry packages compatible with this project.
  final int compatibleCount;

  /// Number of packages usable after setup (e.g. backend required).
  final int setupCount;

  /// Number of packages not applicable to this project.
  final int incompatibleCount;

  /// Total number of registry packages.
  final int totalPackages;

  /// Compatible packages the project does not use yet.
  final List<String> recommendations;

  /// Concrete remediation steps derived from the failing or warning checks.
  final List<String> fixes;

  /// Exit code the command should return.
  final int exitCode;

  /// Count of checks in the given [status].
  int count(String status) =>
      checks.where((check) => check.status == status).length;

  /// Machine-readable JSON payload.
  Map<String, Object?> toJson(String command) => {
    'schemaVersion': 1,
    'command': command,
    'exitCode': exitCode,
    'ok': exitCode == 0,
    'environment': environment,
    'project': {
      'kind': projectKind,
      'name': projectName,
      'dependencies': projectDependencies,
    },
    'checks': [for (final check in checks) check.toJson()],
    'compatibility': {
      'compatible': compatibleCount,
      'needsSetup': setupCount,
      'incompatible': incompatibleCount,
      'total': totalPackages,
      'packages': [for (final package in packages) package.toJson()],
    },
    'recommendations': recommendations,
    'fixes': fixes,
  };
}

/// Writes [report] to [output] as a human-readable diagnosis.
///
/// Kept as a free function for backwards compatibility with embedders that
/// printed a report directly; the command itself routes through the
/// invocation's [OutputSink].
void printDoctorReport(DoctorReport report, [OutputSink? output]) {
  final sink = output ?? _StdoutSink();
  _renderDoctorReport(report).forEach(sink.line);
}

List<String> _renderDoctorReport(DoctorReport report) {
  final checkLines = [for (final check in report.checks) _renderCheck(check)];
  final packageLines = [
    for (final package in report.packages) ..._renderPackage(package),
  ];
  final summary =
      'Compatibility: ${report.compatibleCount} compatible, '
      '${report.setupCount} need setup, ${report.incompatibleCount} not '
      'applicable to this project.';
  final result =
      'Result: ${report.count('pass')} passed, '
      '${report.count('warn')} warnings, ${report.count('fail')} failed.';
  final recommendationLines = [
    for (final recommendation in report.recommendations)
      'Can add: $recommendation',
  ];
  final fixLines = [
    if (report.fixes.isNotEmpty) 'Next steps:',
    for (final fix in report.fixes) '  - $fix',
  ];
  return [
    'LOGIXA / DOCTOR',
    '',
    ...checkLines,
    '',
    'Compatibility:',
    ...packageLines,
    '',
    summary,
    ...recommendationLines,
    ...fixLines,
    result,
  ];
}

String _renderCheck(DoctorCheck check) {
  final status = check.status.toUpperCase().padRight(5);
  return '[$status] ${check.name}: ${check.detail}';
}

List<String> _renderPackage(PackageCompatibility package) {
  final label = _statusLabel(package.status);
  return [
    '  [$label] ${package.descriptor.packageName}',
    for (final reason in package.reasons) '              - $reason',
  ];
}

String _statusLabel(CompatibilityStatus status) => switch (status) {
  CompatibilityStatus.compatible => 'OK     ',
  CompatibilityStatus.needsSetup => 'SETUP  ',
  CompatibilityStatus.incompatible => 'BLOCKED',
};

/// Minimal stdout sink used only when [printDoctorReport] is called without
/// an explicit output sink (legacy embedders).
class _StdoutSink implements OutputSink {
  final ConsoleOutputSink _console = ConsoleOutputSink(
    stdout: stdout,
    stderr: stderr,
  );

  @override
  void line([String text = '']) => _console.line(text);

  @override
  void json(Object payload) {}

  @override
  void warning(String message) {}

  @override
  void error(String message) {}

  @override
  void debug(String message) {}
}
