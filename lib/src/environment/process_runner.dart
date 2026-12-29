import 'dart:async';
import 'dart:io';

/// Outcome of running an external process.
class ProcessResultData {
  /// Creates a captured process result.
  const ProcessResultData({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  /// Process exit code.
  final int exitCode;

  /// Standard output text.
  final String stdout;

  /// Standard error text.
  final String stderr;

  /// Whether the process exited with code zero.
  bool get succeeded => exitCode == 0;

  /// Combined output for diagnostics.
  String get combined => '$stdout$stderr';
}

/// Abstraction over `Process.run` so commands can be tested without
/// spawning real processes.
// ignore: one_member_abstracts
abstract interface class ProcessRunner {
  /// Runs [executable] with [arguments] in [workingDirectory].
  Future<ProcessResultData> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  });
}

/// Real runner backed by `dart:io`'s [Process.run].
class IoProcessRunner implements ProcessRunner {
  /// Creates an IO process runner.
  const IoProcessRunner();

  @override
  Future<ProcessResultData> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    try {
      final result = await Process.run(
        executable,
        arguments,
        workingDirectory: workingDirectory,
        environment: environment,
        runInShell: Platform.isWindows,
      );
      return ProcessResultData(
        exitCode: result.exitCode,
        stdout: '${result.stdout}',
        stderr: '${result.stderr}',
      );
    } on ProcessException catch (error) {
      // A missing executable is a normal condition the caller handles, not a
      // crash: report it with a non-zero code and the OS message.
      return ProcessResultData(
        exitCode: 127,
        stdout: '',
        stderr: error.message,
      );
    }
  }
}
