import 'dart:convert';
import 'dart:io';

/// Output sink used by commands instead of writing to `stdout` directly.
///
/// Keeping output behind this interface is what makes `--json` work uniformly
/// across every command: a command only knows what it wants to report, not
/// how the caller wants it rendered.
abstract interface class OutputSink {
  /// Writes a human-oriented line to standard output.
  void line([String text = '']);

  /// Writes a machine-readable JSON payload (suppressed unless `--json`).
  void json(Object payload);

  /// Writes a warning line to standard error.
  void warning(String message);

  /// Writes an error line to standard error.
  void error(String message);

  /// Writes a verbose diagnostic line to standard error.
  void debug(String message);
}

/// Default implementation writing to [IOSink] streams.
class ConsoleOutputSink implements OutputSink {
  /// Creates a sink writing to the given standard streams.
  ConsoleOutputSink({
    required this.stdout,
    required this.stderr,
    this.jsonMode = false,
    this.verbose = false,
  });

  /// Standard output stream (usually `stdout`).
  final IOSink stdout;

  /// Standard error stream (usually `stderr`).
  final IOSink stderr;

  /// Whether `--json` was requested; suppresses human lines on [stdout].
  final bool jsonMode;

  /// Whether `--verbose` was requested; enables [debug] lines.
  final bool verbose;

  @override
  void line([String text = '']) {
    if (jsonMode) return;
    stdout.writeln(text);
  }

  @override
  void json(Object payload) {
    if (!jsonMode) return;
    stdout.writeln(jsonEncode(payload));
  }

  @override
  void warning(String message) => stderr.writeln('[warn] $message');

  @override
  void error(String message) => stderr.writeln('[error] $message');

  @override
  void debug(String message) {
    if (!verbose) return;
    stderr.writeln('[debug] $message');
  }
}

/// In-memory sink used by tests and other embedded callers.
class BufferOutputSink implements OutputSink {
  /// Creates an empty in-memory sink.
  BufferOutputSink();

  /// Human lines written to standard output.
  final List<String> lines = [];

  /// JSON payloads emitted through [json].
  final List<Object> payloads = [];

  /// Lines written to standard error.
  final List<String> errors = [];

  /// Debug lines, recorded separately so tests can assert on verbosity.
  final List<String> debugLines = [];

  @override
  void line([String text = '']) => lines.add(text);

  @override
  void json(Object payload) => payloads.add(payload);

  @override
  void warning(String message) => errors.add('[warn] $message');

  @override
  void error(String message) => errors.add('[error] $message');

  @override
  void debug(String message) => debugLines.add(message);
}
