import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logixa_cli/logixa_cli.dart';
import 'package:test/test.dart';

/// Scripted HTTP client for pub.dev lookups.
PubDevClient clientAnswering(int status, String body, {bool offline = false}) {
  final mock = MockClient((request) async {
    expect(request.url.path, startsWith('/api/packages/'));
    return http.Response(body, status);
  });
  return PubDevClient(httpClient: mock, offline: offline);
}

void main() {
  group('PubDevClient', () {
    test('returns the latest version on a 200 response', () async {
      final client = clientAnswering(
        200,
        jsonEncode(<String, Object?>{
          'latest': <String, Object?>{'version': '3.5.0'},
        }),
      );
      expect(await client.latestVersion('logixa_db_sync'), '3.5.0');
      final detailed = await client.latestVersionDetailed('logixa_db_sync');
      expect(detailed, isA<PubDevSuccess>());
      expect((detailed as PubDevSuccess).version, '3.5.0');
    });

    test('offline mode never touches the network', () async {
      var requests = 0;
      final client = PubDevClient(
        offline: true,
        httpClient: MockClient((request) async {
          requests++;
          return http.Response('{}', 200);
        }),
      );
      final result = await client.latestVersionDetailed('logixa_db_sync');
      expect(result, isA<PubDevError>());
      expect((result as PubDevError).failure.kind, PubDevFailureKind.offline);
      expect(requests, 0);
      expect(await client.latestVersion('logixa_db_sync'), isNull);
    });

    test('404 is reported as notFound', () async {
      final client = clientAnswering(404, '{"error":"not found"}');
      final result = await client.latestVersionDetailed('logixa_cli');
      expect((result as PubDevError).failure.kind, PubDevFailureKind.notFound);
      expect(result.failure.statusCode, 404);
    });

    test('5xx is reported as a retryable http failure', () async {
      final client = clientAnswering(503, 'unavailable');
      final result = await client.latestVersionDetailed('logixa_math');
      final failure = (result as PubDevError).failure;
      expect(failure.kind, PubDevFailureKind.http);
      expect(failure.statusCode, 503);
      expect(failure.isRetryable, isTrue);
    });

    test('malformed JSON bodies are reported as invalidResponse', () async {
      final client = clientAnswering(200, 'not-json');
      final result = await client.latestVersionDetailed('logixa_math');
      expect(
        (result as PubDevError).failure.kind,
        PubDevFailureKind.invalidResponse,
      );
    });

    test('a JSON body without latest.version is invalidResponse', () async {
      final client = clientAnswering(
        200,
        jsonEncode(<String, Object?>{'latest': <String, Object?>{}}),
      );
      final result = await client.latestVersionDetailed('logixa_math');
      expect(
        (result as PubDevError).failure.kind,
        PubDevFailureKind.invalidResponse,
      );
    });

    test('withOffline preserves the injected transport', () async {
      final client = clientAnswering(
        200,
        jsonEncode(<String, Object?>{
          'latest': <String, Object?>{'version': '1.0.0'},
        }),
      );
      final offline = client.withOffline(true);
      final result = await offline.latestVersionDetailed('logixa_math');
      expect((result as PubDevError).failure.kind, PubDevFailureKind.offline);
    });
  });
}
