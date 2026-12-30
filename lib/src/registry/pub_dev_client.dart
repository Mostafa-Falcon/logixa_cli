import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Why a pub.dev lookup could not return a version.
enum PubDevFailureKind {
  /// `--offline` was requested; no network call was attempted.
  offline,

  /// The package is not published on pub.dev (404).
  notFound,

  /// The request could not reach pub.dev (DNS, socket, timeout).
  network,

  /// pub.dev answered with an unexpected HTTP status.
  http,

  /// pub.dev answered with a body that is not the expected JSON shape.
  invalidResponse,
}

/// Typed failure returned by [PubDevClient.latestVersionDetailed].
class PubDevFailure {
  /// Creates a failure.
  const PubDevFailure({
    required this.kind,
    required this.message,
    this.statusCode,
  });

  /// Failure category, stable for callers.
  final PubDevFailureKind kind;

  /// Human-readable explanation.
  final String message;

  /// HTTP status code when the failure came from a response.
  final int? statusCode;

  /// Whether the failure is worth retrying later.
  bool get isRetryable =>
      kind == PubDevFailureKind.network || kind == PubDevFailureKind.http;

  @override
  String toString() => 'PubDevFailure(${kind.name}): $message';
}

/// Result of one pub.dev lookup.
sealed class PubDevResult {
  /// Creates a result.
  const PubDevResult();
}

/// The package exists; [version] is the latest published version.
class PubDevSuccess extends PubDevResult {
  /// Creates a success result.
  const PubDevSuccess(this.version);

  /// Latest published version on pub.dev.
  final String version;
}

/// The lookup failed; [failure] explains why.
class PubDevError extends PubDevResult {
  /// Creates an error result.
  const PubDevError(this.failure);

  /// Why the lookup failed.
  final PubDevFailure failure;
}

/// Fetches the latest published version of a package from pub.dev.
///
/// Pub.dev stays the single source of truth for *published* versions; this
/// client only reads metadata and never caches versions inside the registry.
/// It is the only place in the CLI allowed to touch the network, and it
/// honours the offline policy itself so a caller cannot forget.
class PubDevClient {
  /// Creates a client; [httpClient] is injectable for tests.
  PubDevClient({
    http.Client? httpClient,
    this.baseUrl = 'https://pub.dev',
    this.offline = false,
  }) : _http = httpClient ?? http.Client();

  final http.Client _http;

  /// Base URL of the pub API (overridable for tests).
  final String baseUrl;

  /// Whether all network access is blocked for this invocation.
  final bool offline;

  /// Returns a client bound to the same transport with the offline policy
  /// set to [value]; used when settings are finalised after construction.
  PubDevClient withOffline(bool value) =>
      PubDevClient(httpClient: _http, baseUrl: baseUrl, offline: value);

  /// Returns the latest version string for [package], or `null` on any
  /// failure. Prefer [latestVersionDetailed] when the reason matters.
  Future<String?> latestVersion(
    String package, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final result = await latestVersionDetailed(package, timeout: timeout);
    return switch (result) {
      PubDevSuccess(:final version) => version,
      PubDevError() => null,
    };
  }

  /// Returns the latest version or a typed failure explaining what went wrong.
  Future<PubDevResult> latestVersionDetailed(
    String package, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (offline) {
      return const PubDevError(
        PubDevFailure(
          kind: PubDevFailureKind.offline,
          message: 'Offline mode is enabled; pub.dev was not queried.',
        ),
      );
    }
    if (package.isEmpty || !RegExp(r'^[a-z0-9_]+$').hasMatch(package)) {
      return PubDevError(
        PubDevFailure(
          kind: PubDevFailureKind.notFound,
          message: '"$package" is not a valid pub package name.',
        ),
      );
    }

    final uri = Uri.parse('$baseUrl/api/packages/$package');
    final http.Response response;
    try {
      response = await _http.get(uri).timeout(timeout);
    } on TimeoutException {
      return PubDevError(
        PubDevFailure(
          kind: PubDevFailureKind.network,
          message:
              'pub.dev did not answer within ${timeout.inSeconds}s. Check '
              'your connection or use --offline.',
        ),
      );
    } on Object catch (error) {
      return PubDevError(
        PubDevFailure(
          kind: PubDevFailureKind.network,
          message: 'pub.dev is unreachable: $error',
        ),
      );
    }

    if (response.statusCode == 404) {
      return PubDevError(
        PubDevFailure(
          kind: PubDevFailureKind.notFound,
          statusCode: 404,
          message: '$package is not published on pub.dev.',
        ),
      );
    }
    if (response.statusCode != 200) {
      return PubDevError(
        PubDevFailure(
          kind: PubDevFailureKind.http,
          statusCode: response.statusCode,
          message: 'pub.dev answered HTTP ${response.statusCode}.',
        ),
      );
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return const PubDevError(
          PubDevFailure(
            kind: PubDevFailureKind.invalidResponse,
            message: 'pub.dev returned a non-object JSON body.',
          ),
        );
      }
      final latest = decoded['latest'];
      final version = latest is Map<String, dynamic> ? latest['version'] : null;
      if (version is! String || version.isEmpty) {
        return const PubDevError(
          PubDevFailure(
            kind: PubDevFailureKind.invalidResponse,
            message: 'pub.dev response has no latest.version field.',
          ),
        );
      }
      return PubDevSuccess(version);
    } on FormatException catch (error) {
      return PubDevError(
        PubDevFailure(
          kind: PubDevFailureKind.invalidResponse,
          message: 'pub.dev returned invalid JSON: ${error.message}',
        ),
      );
    }
  }

  /// Closes the underlying HTTP client.
  void close() => _http.close();
}
