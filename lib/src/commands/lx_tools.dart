import 'dart:convert';
import 'dart:io';

import 'package:logixa_cli/src/core/command.dart';
import 'package:logixa_cli/src/core/context.dart';
import 'package:logixa_cli/src/core/errors.dart';

/// One event read from an `LxDevTools` JSON export.
///
/// The shape matches `LxDevToolsEvent.toJson()` in `logixa_state`:
/// `kind` (`create` / `change` / `error` / `dispose`), `sequence`, `timestamp`
/// and optional `label`, `owner`, `previous`, `next`, `error`.
class LxToolsEvent {
  /// Creates an event record.
  const LxToolsEvent({
    required this.kind,
    required this.sequence,
    required this.timestamp,
    this.label,
    this.owner,
    this.previous,
    this.next,
    this.error,
  });

  /// Parses one JSON object from an `LxDevTools` export.
  ///
  /// Throws [FormatException] when [json] is not an object or has no string
  /// `kind`, so the caller can report the offending event.
  factory LxToolsEvent.fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const FormatException('Event must be a JSON object.');
    }
    final kind = json['kind'];
    if (kind is! String || kind.isEmpty) {
      throw const FormatException('Event is missing a string "kind".');
    }
    final sequence = json['sequence'];
    final timestamp = json['timestamp'];
    return LxToolsEvent(
      kind: kind,
      sequence: sequence is int ? sequence : -1,
      timestamp: timestamp is String ? DateTime.tryParse(timestamp) : null,
      label: json['label'] as String?,
      owner: json['owner'] as String?,
      previous: json['previous']?.toString(),
      next: json['next']?.toString(),
      error: json['error']?.toString(),
    );
  }

  /// Event category (`create`, `change`, `error`, `dispose`).
  final String kind;

  /// Capture index in the source `LxDevTools` ring buffer.
  final int sequence;

  /// UTC timestamp when the event was captured.
  final DateTime? timestamp;

  /// Debug label of the signal/store involved, when known.
  final String? label;

  /// Runtime type of the owner, when known.
  final String? owner;

  /// Value before a change.
  final String? previous;

  /// Value after a change.
  final String? next;

  /// Error text for error events.
  final String? error;

  /// Serializes the event back to the same map shape used by the source
  /// export, so a generated trace can be fed back into this command.
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind,
    'sequence': sequence,
    if (timestamp != null) 'timestamp': timestamp!.toIso8601String(),
    if (label != null) 'label': label,
    if (owner != null) 'owner': owner,
    if (previous != null) 'previous': previous,
    if (next != null) 'next': next,
    if (error != null) 'error': error,
  };

  /// One-line representation used by the text viewer.
  String toLine() {
    final time = timestamp == null ? '--:--:--.---' : _formatTime(timestamp!);
    final buffer = StringBuffer()
      ..write('$time  ')
      ..write(kind.padRight(7));
    final label = this.label;
    if (label != null && label.isNotEmpty) {
      buffer.write(' $label');
    }
    final owner = this.owner;
    if (owner != null && owner.isNotEmpty) {
      buffer.write(' ($owner)');
    }
    if (kind == 'change' && (previous != null || next != null)) {
      buffer.write(' $previous -> $next');
    }
    if (error != null) {
      buffer.write(' error: $error');
    }
    return buffer.toString();
  }
}

/// Summary of one state transition found in a trace.
class LxToolsTransition {
  /// Creates a transition record.
  const LxToolsTransition({
    required this.label,
    required this.previous,
    required this.next,
  });

  /// Debug label of the changed signal or bloc.
  final String label;

  /// Value before the transition.
  final String? previous;

  /// Value after the transition.
  final String? next;

  /// Human-readable form.
  String toLine() => '$label: $previous -> $next';
}

/// Aggregated report over a set of [LxToolsEvent]s.
class LxToolsSummary {
  /// Computes the report for [events].
  LxToolsSummary(List<LxToolsEvent> events)
    : eventCount = events.length,
      _kinds = _countKinds(events),
      labels = _countLabels(events),
      transitions = <LxToolsTransition>[] {
    for (final event in events) {
      if (event.kind == 'change') {
        transitions.add(
          LxToolsTransition(
            label: event.label ?? event.owner ?? 'unlabeled',
            previous: event.previous,
            next: event.next,
          ),
        );
      }
    }
    labels = _sortedCounts(labels);
  }

  /// Total number of events in the trace.
  final int eventCount;

  final Map<String, int> _kinds;

  /// Number of events per kind.
  Map<String, int> get kinds => Map<String, int>.unmodifiable(_kinds);

  /// Number of change events per label, most frequent first.
  Map<String, int> labels;

  /// Every `change` event in capture order.
  final List<LxToolsTransition> transitions;

  /// Number of change events.
  int get changeCount => _kinds['change'] ?? 0;

  /// Number of error events.
  int get errorCount => _kinds['error'] ?? 0;

  /// Serializes the summary for `--json`.
  Map<String, Object?> toJson() => <String, Object?>{
    'events': eventCount,
    'kinds': kinds,
    'labels': labels,
    'changes': changeCount,
    'errors': errorCount,
  };

  static Map<String, int> _countKinds(List<LxToolsEvent> events) {
    final counts = <String, int>{};
    for (final event in events) {
      counts[event.kind] = (counts[event.kind] ?? 0) + 1;
    }
    return counts;
  }

  static Map<String, int> _countLabels(List<LxToolsEvent> events) {
    final counts = <String, int>{};
    for (final event in events) {
      if (event.kind != 'change') {
        continue;
      }
      final label = event.label ?? event.owner ?? 'unlabeled';
      counts[label] = (counts[label] ?? 0) + 1;
    }
    return counts;
  }

  static Map<String, int> _sortedCounts(Map<String, int> counts) {
    final entries = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    return <String, int>{for (final entry in entries) entry.key: entry.value};
  }
}

/// Reads an `LxDevTools` export (as written by `LxDevTools.exportJson()`) and
/// renders it as a text timeline, a summary, or a standalone HTML viewer.
///
/// The command is pure Dart and works in any Dart/Flutter project:
///
/// ```text
/// logixa lx-tools devtools.json             # timeline + summary
/// logixa lx-tools devtools.json --summary   # counts only
/// logixa lx-tools devtools.json --html trace.html
/// ```
class LxToolsCommand extends CliCommand {
  /// Creates the `lx-tools` command.
  const LxToolsCommand();

  @override
  String get name => 'lx-tools';

  @override
  String get description =>
      'Render an LxDevTools JSON export as a timeline, summary or HTML viewer.';

  @override
  String get usage => 'logixa lx-tools <export.json> [options]';

  @override
  String get helpBody => '''
Options:
  --summary            Print aggregated counts instead of the full timeline.
  --html <path>        Write a standalone HTML viewer to <path>.
  --kind <kind>        Only show events of one kind (create, change, error, dispose).
  --out <path>         Write the JSON timeline to <path> (default: stdout).
  --limit <n>          Only show the last <n> events (timeline/summary).

Reads the file produced by `LxDevTools.exportJson()`.''';

  @override
  Future<CommandResult> run(CliContext context, List<String> arguments) async {
    // `--json` may arrive as a command flag even though the CLI normally
    // strips global flags before the command sees them.
    final parsed = _parseArguments(arguments);
    final source = parsed.source;
    if (source == null) {
      throw UsageError('Missing export file.', usage: usage);
    }
    // Resolve relative paths against the invocation's working directory (the
    // CLI's directory override in tests, `Directory.current` in production).
    final file = File(_resolve(context, source));
    if (!file.existsSync()) {
      throw ProjectError('Export file not found: ${file.path}');
    }

    final List<LxToolsEvent> events;
    try {
      events = parseExport(file.readAsStringSync());
    } on FormatException catch (error) {
      throw _InvalidExportError(error.message);
    }

    final kind = parsed.kind;
    final filtered = kind == null
        ? events
        : events.where((event) => event.kind == kind).toList();
    final limit = parsed.limit;
    final selected = limit != null && filtered.length > limit
        ? filtered.sublist(filtered.length - limit)
        : filtered;
    final summary = LxToolsSummary(selected);

    // `--json` may be consumed by the CLI's global flag parser (so it never
    // reaches `arguments`) or left on the command; honour both.
    final wantsJson = parsed.json || context.settings.json;
    if (wantsJson) {
      context.output.json(<String, Object?>{
        'schemaVersion': 1,
        'command': name,
        'source': source,
        'summary': summary.toJson(),
        'events': [for (final event in selected) event.toJson()],
      });
    }

    final htmlPath = parsed.htmlPath;
    if (htmlPath != null) {
      final html = renderTraceHtml(
        title: parsed.title ?? source,
        events: selected,
      );
      File(_resolve(context, htmlPath))
        ..createSync(recursive: true)
        ..writeAsStringSync(html);
      if (!wantsJson) {
        context.output.line('HTML viewer written to $htmlPath');
      }
    }

    if (parsed.summary || wantsJson) {
      if (!wantsJson) {
        context.output.line(formatSummary(summary));
      }
    } else {
      for (final line in formatTimeline(selected)) {
        context.output.line(line);
      }
      context.output.line();
      context.output.line(formatSummary(summary));
    }

    final outPath = parsed.outPath;
    if (outPath != null) {
      File(_resolve(context, outPath)).writeAsStringSync(
        const JsonEncoder.withIndent('  ')
            .convert([for (final event in selected) event.toJson()]),
      );
      if (!wantsJson) {
        context.output.line('JSON timeline written to $outPath');
      }
    }

    return const CommandResult.ok();
  }

  /// Resolves [path] against the CLI working directory when it is relative.
  static String _resolve(CliContext context, String path) {
    final isAbsolute =
        path.startsWith('/') ||
        path.startsWith(r'\\') ||
        RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);
    return isAbsolute ? path : '${context.workingDirectory}/$path';
  }

  static _LxToolsArguments _parseArguments(List<String> arguments) {
    String? source;
    String? htmlPath;
    String? outPath;
    String? kind;
    String? title;
    int? limit;
    var summary = false;
    var json = false;

    for (var i = 0; i < arguments.length; i++) {
      final argument = arguments[i];
      switch (argument) {
        case '--summary':
          summary = true;
        case '--json':
          json = true;
        case '--html':
          htmlPath = _requireValue(arguments, ++i, '--html');
        case '--out':
          outPath = _requireValue(arguments, ++i, '--out');
        case '--kind':
          kind = _requireValue(arguments, ++i, '--kind');
          const kinds = {'create', 'change', 'error', 'dispose'};
          if (!kinds.contains(kind)) {
            throw UsageError(
              'Unknown --kind "$kind". Expected one of: create, change, '
              'error, dispose.',
            );
          }
        case '--title':
          title = _requireValue(arguments, ++i, '--title');
        case '--limit':
          final raw = _requireValue(arguments, ++i, '--limit');
          limit = int.tryParse(raw);
          if (limit == null || limit <= 0) {
            throw const UsageError('--limit expects a positive integer.');
          }
        default:
          if (argument.startsWith('-')) {
            throw UsageError('Unknown option "$argument".');
          }
          if (source != null) {
            throw UsageError('Unexpected argument "$argument".');
          }
          source = argument;
      }
    }

    return _LxToolsArguments(
      source: source,
      htmlPath: htmlPath,
      outPath: outPath,
      kind: kind,
      title: title,
      limit: limit,
      summary: summary,
      json: json,
    );
  }

  static String _requireValue(List<String> arguments, int index, String flag) {
    if (index >= arguments.length || arguments[index].startsWith('-')) {
      throw UsageError('Missing value for $flag.');
    }
    return arguments[index];
  }
}

class _LxToolsArguments {
  const _LxToolsArguments({
    this.source,
    this.htmlPath,
    this.outPath,
    this.kind,
    this.title,
    this.limit,
    this.summary = false,
    this.json = false,
  });

  final String? source;
  final String? htmlPath;
  final String? outPath;
  final String? kind;
  final String? title;
  final int? limit;
  final bool summary;
  final bool json;
}

/// Parses the JSON array produced by `LxDevTools.exportJson()`.
///
/// Throws [FormatException] for malformed JSON, a non-list top level, or an
/// event object that does not have a string `kind`.
List<LxToolsEvent> parseExport(String source) {
  final decoded = jsonDecode(source);
  if (decoded is! List<Object?>) {
    throw const FormatException('Expected a JSON array of events.');
  }
  final events = <LxToolsEvent>[];
  for (var i = 0; i < decoded.length; i++) {
    try {
      events.add(LxToolsEvent.fromJson(decoded[i]));
    } on FormatException catch (error) {
      throw FormatException('Event at index $i: ${error.message}');
    }
  }
  return events;
}

/// Formats the timeline of [events] as text lines.
List<String> formatTimeline(List<LxToolsEvent> events) => <String>[
  for (final event in events) event.toLine(),
];

/// Formats a human-readable summary block for [summary].
String formatSummary(LxToolsSummary summary) {
  final buffer = StringBuffer()
    ..writeln('LxDevTools trace: ${summary.eventCount} event(s)')
    ..writeln(
      '  kinds: ${summary.kinds.isEmpty ? '-' : summary.kinds.entries.map((e) => '${e.key}=${e.value}').join(', ')}',
    );
  if (summary.labels.isNotEmpty) {
    buffer.writeln('  labels:');
    for (final entry in summary.labels.entries) {
      buffer.writeln('    ${entry.key}: ${entry.value}');
    }
  }
  return buffer.toString().trimRight();
}

/// Renders a self-contained HTML viewer for [events] (no network, no assets).
String renderTraceHtml({
  required String title,
  required List<LxToolsEvent> events,
}) {
  final summary = LxToolsSummary(events);
  final rows = StringBuffer();
  for (final event in events) {
    final colorClass = switch (event.kind) {
      'error' => 'kind-error',
      'change' => 'kind-change',
      'create' => 'kind-create',
      'dispose' => 'kind-dispose',
      _ => 'kind-other',
    };
    rows
      ..write('<tr class="$colorClass">')
      ..write('<td class="seq">${event.sequence}</td>')
      ..write('<td class="kind">${_escapeHtml(event.kind)}</td>')
      ..write(
        '<td>${_escapeHtml(event.timestamp?.toIso8601String() ?? '-')}</td>',
      )
      ..write('<td>${_escapeHtml(event.label ?? '-')}</td>')
      ..write('<td>${_escapeHtml(event.owner ?? '-')}</td>')
      ..write('<td>${_escapeHtml(event.previous ?? '-')}</td>')
      ..write('<td>${_escapeHtml(event.next ?? '-')}</td>')
      ..write('<td>${_escapeHtml(event.error ?? '-')}</td>')
      ..write('</tr>\n');
  }
  final titleHtml = _escapeHtml(title);
  final kindsHtml = _escapeHtml(
    summary.kinds.entries.map((e) => '${e.key}=${e.value}').join(', '),
  );
  final labelsHtml = _escapeHtml(
    summary.labels.entries.map((e) => '${e.key}: ${e.value}').join('  ·  '),
  );
  return '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>LxDevTools trace — $titleHtml</title>
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; }
  body { margin: 0; padding: 24px; background: #0b1020; color: #e6ebf5;
         font: 13px/1.45 "Segoe UI", system-ui, sans-serif; }
  h1 { margin: 0 0 6px; font-size: 18px; letter-spacing: .2px; }
  .sub { color: #93a1bd; margin-bottom: 18px; }
  .cards { display: flex; flex-wrap: wrap; gap: 10px; margin-bottom: 18px; }
  .card { background: #131a2e; border: 1px solid #1f2a48; border-radius: 10px;
          padding: 10px 14px; min-width: 110px; }
  .card .n { font-size: 20px; font-weight: 600; }
  .card .k { color: #93a1bd; font-size: 11px; text-transform: uppercase;
             letter-spacing: .6px; }
  table { width: 100%; border-collapse: collapse; background: #0f1528;
          border: 1px solid #1f2a48; border-radius: 10px; overflow: hidden; }
  th, td { text-align: left; padding: 7px 10px; border-bottom: 1px solid #18213c;
           vertical-align: top; }
  th { background: #131a2e; color: #93a1bd; font-size: 11px;
       text-transform: uppercase; letter-spacing: .6px; }
  tr:last-child td { border-bottom: 0; }
  .seq { color: #63718f; width: 56px; }
  .kind { font-weight: 600; }
  .kind-change td.kind { color: #6ea8ff; }
  .kind-create td.kind { color: #6ee7a8; }
  .kind-dispose td.kind { color: #93a1bd; }
  .kind-error td.kind { color: #ff7b7b; }
  .kind-error { background: rgba(255, 123, 123, .06); }
  footer { margin-top: 14px; color: #63718f; font-size: 11px; }
</style>
</head>
<body>
  <h1>LxDevTools trace</h1>
  <div class="sub">$titleHtml</div>
  <div class="cards">
    <div class="card"><div class="n">${summary.eventCount}</div><div class="k">events</div></div>
    <div class="card"><div class="n">${summary.changeCount}</div><div class="k">changes</div></div>
    <div class="card"><div class="n">${summary.errorCount}</div><div class="k">errors</div></div>
  </div>
  <div class="sub">kinds: $kindsHtml</div>
  <div class="sub">labels: $labelsHtml</div>
  <table>
    <thead><tr>
      <th>#</th><th>Kind</th><th>Timestamp</th><th>Label</th><th>Owner</th>
      <th>Previous</th><th>Next</th><th>Error</th>
    </tr></thead>
    <tbody>
$rows    </tbody>
  </table>
  <footer>Generated by logixa lx-tools · ${events.length} event(s) · self-contained, no network</footer>
</body>
</html>
''';
}

String _escapeHtml(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String _formatTime(DateTime timestamp) {
  final utc = timestamp.toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  String three(int value) => value.toString().padLeft(3, '0');
  return '${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)}'
      '.${three(utc.millisecond)}';
}

/// Raised when the export file exists but is not valid `LxDevTools` JSON.
class _InvalidExportError extends CliError {
  const _InvalidExportError(String detail)
    : super('invalid-export', 'Invalid LxDevTools export: $detail');
}
