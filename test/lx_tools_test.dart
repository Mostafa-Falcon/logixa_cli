import 'dart:convert';
import 'dart:io';

import 'package:logixa_cli/logixa_cli.dart';
import 'package:test/test.dart';

String _export(List<Map<String, Object?>> events) =>
    const JsonEncoder.withIndent('  ').convert(events);

const _sampleEvents = <Map<String, Object?>>[
  {
    'kind': 'create',
    'sequence': 0,
    'timestamp': '2027-01-02T16:00:00.000Z',
    'owner': 'LxStore',
  },
  {
    'kind': 'change',
    'sequence': 1,
    'timestamp': '2027-01-02T16:00:00.100Z',
    'label': 'counter',
    'owner': 'LxSignal<int>',
    'previous': '0',
    'next': '1',
  },
  {
    'kind': 'change',
    'sequence': 2,
    'timestamp': '2027-01-02T16:00:00.200Z',
    'label': 'counter',
    'owner': 'LxSignal<int>',
    'previous': '1',
    'next': '2',
  },
  {
    'kind': 'error',
    'sequence': 3,
    'timestamp': '2027-01-02T16:00:00.300Z',
    'label': 'CounterBloc',
    'owner': 'LxBloc',
    'error': 'Bad state: boom',
  },
  {
    'kind': 'dispose',
    'sequence': 4,
    'timestamp': '2027-01-02T16:00:00.400Z',
    'owner': 'LxStore',
  },
];

/// Runs `logixa lx-tools …` against a temp project with [export] written to
/// `devtools.json`.
Future<({int exitCode, BufferOutputSink output, String dir})> runLxTools(
  List<String> arguments, {
  String? export,
}) async {
  final temp = await Directory.systemTemp.createTemp('logixa_lxtools_');
  addTearDown(() => temp.delete(recursive: true));
  final events =
      export ??
      _export(<Map<String, Object?>>[for (final event in _sampleEvents) event]);
  File('${temp.path}/devtools.json').writeAsStringSync(events);
  final output = BufferOutputSink();
  final cli = LogixaCli(
    environmentProbe: EnvironmentProbe(
      runner: _NoopRunner(),
      workingDirectoryOverride: temp,
    ),
    outputFactory: (_) => output,
  );
  // `--json` is a global flag, so it must precede the command name.
  final json = arguments.contains('--json');
  final rest = arguments.where((a) => a != '--json').toList();
  final code = await cli.run([if (json) '--json', 'lx-tools', ...rest]);
  return (exitCode: code, output: output, dir: temp.path);
}

class _NoopRunner implements ProcessRunner {
  @override
  Future<ProcessResultData> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async => const ProcessResultData(exitCode: 0, stdout: '', stderr: '');
}

void main() {
  group('LxToolsEvent parsing', () {
    test('parses the export shape written by LxDevTools', () {
      final events = parseExport(
        _export(<Map<String, Object?>>[for (final e in _sampleEvents) e]),
      );
      expect(events, hasLength(5));
      expect(events.first.kind, 'create');
      expect(events[1].label, 'counter');
      expect(events[1].previous, '0');
      expect(events[1].next, '1');
      expect(events[3].error, 'Bad state: boom');
      expect(events[4].timestamp, DateTime.utc(2027, 1, 2, 16, 0, 0, 400));
    });

    test('rejects malformed JSON and non-list payloads', () {
      expect(() => parseExport('not json'), throwsFormatException);
      expect(() => parseExport('{"kind": "create"}'), throwsFormatException);
      expect(() => parseExport('[{"sequence": 1}]'), throwsFormatException);
      expect(
        () => parseExport('[{"kind": "change"}, 42]'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Event at index 1'),
          ),
        ),
      );
    });

    test('round-trips through toJson', () {
      final events = parseExport(
        _export(<Map<String, Object?>>[for (final e in _sampleEvents) e]),
      );
      final again = parseExport(
        jsonEncode(<Object?>[for (final e in events) e.toJson()]),
      );
      expect(again.map((e) => e.toJson()), events.map((e) => e.toJson()));
    });
  });

  group('LxToolsSummary', () {
    test('counts events, kinds and labels', () {
      final events = parseExport(
        _export(<Map<String, Object?>>[for (final e in _sampleEvents) e]),
      );
      final summary = LxToolsSummary(events);
      expect(summary.eventCount, 5);
      expect(summary.changeCount, 2);
      expect(summary.errorCount, 1);
      expect(summary.kinds['create'], 1);
      expect(summary.kinds['dispose'], 1);
      expect(summary.labels, {'counter': 2});
      expect(summary.transitions, hasLength(2));
      expect(summary.transitions.first.toLine(), 'counter: 0 -> 1');
    });
  });

  group('logixa lx-tools command', () {
    test('prints a timeline and a summary for an export', () async {
      final result = await runLxTools(['devtools.json']);
      expect(
        result.exitCode,
        ExitCodes.success,
        reason: result.output.lines.join('\n'),
      );
      final text = result.output.lines.join('\n');
      expect(text, contains('16:00:00.000  create'));
      expect(text, contains('counter'));
      expect(text, contains('0 -> 1'));
      expect(text, contains('error: Bad state: boom'));
      expect(text, contains('LxDevTools trace: 5 event(s)'));
    });

    test('--summary prints only the aggregated block', () async {
      final result = await runLxTools(['devtools.json', '--summary']);
      expect(result.exitCode, ExitCodes.success);
      final text = result.output.lines.join('\n');
      expect(text, contains('LxDevTools trace: 5 event(s)'));
      expect(text, contains('change=2'));
      expect(text, isNot(contains('0 -> 1')));
    });

    test('--kind filters to one event kind', () async {
      final result = await runLxTools(['devtools.json', '--kind', 'error']);
      expect(result.exitCode, ExitCodes.success);
      final text = result.output.lines.join('\n');
      expect(text, contains('error'));
      expect(text, isNot(contains('0 -> 1')));
    });

    test('--limit keeps the last events', () async {
      final result = await runLxTools(['devtools.json', '--limit', '2']);
      expect(result.exitCode, ExitCodes.success);
      final text = result.output.lines.join('\n');
      expect(text, contains('LxDevTools trace: 2 event(s)'));
      expect(text, contains('dispose'));
      expect(text, isNot(contains('0 -> 1')));
    });

    test('--html writes a self-contained viewer', () async {
      final result = await runLxTools([
        'devtools.json',
        '--html',
        'trace viewer.html',
      ]);
      expect(result.exitCode, ExitCodes.success);
      final html = File('${result.dir}/trace viewer.html').readAsStringSync();
      expect(html, startsWith('<!DOCTYPE html>'));
      expect(html, contains('LxDevTools trace'));
      expect(html, contains('Bad state: boom'));
      expect(html, isNot(contains('http://')));
      expect(html, isNot(contains('https://')));
    });

    test('--out writes a JSON timeline that can be re-read', () async {
      final result = await runLxTools([
        'devtools.json',
        '--out',
        'timeline.json',
      ]);
      expect(result.exitCode, ExitCodes.success);
      final written = File('${result.dir}/timeline.json').readAsStringSync();
      expect(parseExport(written), hasLength(5));
    });

    test('--json emits one machine-readable payload', () async {
      final result = await runLxTools(['devtools.json', '--json']);
      expect(result.exitCode, ExitCodes.success);
      final payload = result.output.payloads.single as Map<String, Object?>;
      expect(payload['command'], 'lx-tools');
      expect((payload['summary']! as Map<String, Object?>)['changes'], 2);
      expect(payload['events'], hasLength(5));
    });

    test('missing file argument is a usage error', () async {
      final result = await runLxTools([]);
      expect(result.exitCode, ExitCodes.usage);
    });

    test('unknown file is reported as a project error', () async {
      final result = await runLxTools(['nope.json']);
      expect(result.exitCode, ExitCodes.project);
      expect(result.output.errors.join('\n'), contains('not found'));
    });

    test('invalid export is reported as a failure', () async {
      final result = await runLxTools([
        'devtools.json',
      ], export: '{"not": "a list"}');
      expect(result.exitCode, ExitCodes.failure);
    });

    test('unknown --kind is a usage error', () async {
      final result = await runLxTools(['devtools.json', '--kind', 'bogus']);
      expect(result.exitCode, ExitCodes.usage);
    });
  });
}
