import 'package:logixa_cli/src/core/output.dart';
import 'package:logixa_logger/logixa_logger.dart';

/// A bounded, structured log of one CLI invocation.
///
/// Records are kept in a [MemoryLogSink] (never printed), so commands and
/// tests can inspect what happened without polluting stdout/stderr. The
/// pipeline is flushed at the end of the run so any sink attached to it has
/// delivered every record.
class CliLog {
  /// Creates a log with a memory sink of [capacity] records.
  CliLog({int capacity = 200}) : sink = MemoryLogSink(capacity: capacity) {
    _pipeline = LogPipeline(minLevel: LogLevel.trace, sinks: <LogSink>[sink]);
    logger = _pipeline.module('logixa_cli');
  }

  /// The in-memory sink that receives every record.
  final MemoryLogSink sink;

  late final LogPipeline _pipeline;

  /// The logger module used by the CLI.
  late final LogixaLogger logger;

  /// Logs a debug record.
  void debug(String message, {Map<String, Object?> context = const {}}) =>
      logger.debug(message, context: context);

  /// Logs an info record.
  void info(String message, {Map<String, Object?> context = const {}}) =>
      logger.info(message, context: context);

  /// Logs a warning record.
  void warn(
    String message, {
    Map<String, Object?> context = const {},
    Object? error,
  }) => logger.warn(message, context: context, error: error);

  /// Logs an error record.
  void error(
    String message, {
    Map<String, Object?> context = const {},
    Object? error,
    StackTrace? stackTrace,
  }) => logger.error(
    message,
    context: context,
    error: error,
    stackTrace: stackTrace,
  );

  /// Records captured so far, oldest first.
  List<LogRecord> get records => sink.records;

  /// Flushes and disposes the pipeline. Safe to call more than once.
  Future<void> close() => _pipeline.dispose();
}

/// Writes one record to [OutputSink.debug] (shown only with `--verbose`).
///
/// This is the bridge between the structured log and the human-facing
/// `--verbose` stream: nothing is shown unless the user asked for it.
void mirrorRecordToOutput(LogRecord record, OutputSink output) {
  output.debug('[${record.level.name}] ${record.module}: ${record.message}');
}
