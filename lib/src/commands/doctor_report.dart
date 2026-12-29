import 'dart:io';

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
/// commands (future `create`, `add`) can reuse the same diagnosis.
class DoctorReport {
  /// Creates a doctor report.
  const DoctorReport({
    required this.environment,
    required this.projectKind,
    required this.projectName,
    required this.projectDependencies,
    required this.checks,
    required this.compatibleCount,
    required this.setupCount,
    required this.incompatibleCount,
    required this.totalPackages,
    required this.exitCode,
  });

  /// Host environment summary.
  final Map<String, Object?> environment;

  /// Project kind name (`dartPackage`, `flutterApp`, `none`).
  final String projectKind;

  /// Project name from `pubspec.yaml`, if any.
  final String? projectName;

  /// Logixa packages already used by the project.
  final List<String> projectDependencies;

  /// All individual checks.
  final List<DoctorCheck> checks;

  /// Number of registry packages compatible with this project.
  final int compatibleCount;

  /// Number of packages usable after setup (e.g. backend required).
  final int setupCount;

  /// Number of packages not applicable to this project.
  final int incompatibleCount;

  /// Total number of registry packages.
  final int totalPackages;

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
    },
  };
}

/// Writes [report] to standard output as a human-readable table.
void printDoctorReport(DoctorReport report) {
  stdout
    ..writeln('LOGIXA / DOCTOR')
    ..writeln();
  for (final check in report.checks) {
    final status = check.status.toUpperCase().padRight(5);
    stdout.writeln('[$status] ${check.name}: ${check.detail}');
  }
  stdout
    ..writeln()
    ..writeln(
      'Compatibility: ${report.compatibleCount} compatible, '
      '${report.setupCount} need setup, ${report.incompatibleCount} not '
      'applicable to this project.',
    )
    ..writeln(
      'Result: ${report.count('pass')} passed, ${report.count('warn')} '
      'warnings, ${report.count('fail')} failed.',
    );
}
