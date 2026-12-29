import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Fetches the latest published version of a package from pub.dev.
///
/// Pub.dev stays the single source of truth for *published* versions; this
/// client only reads metadata and never caches versions inside the registry.
class PubDevClient {
  /// Creates a client; [httpClient] is injectable for tests.
  PubDevClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  /// Returns the latest version string for [package], or `null` when the
  /// package is unknown, unpublished, or the network is unavailable.
  Future<String?> latestVersion(
    String package, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    try {
      final response = await _http
          .get(Uri.parse('https://pub.dev/api/packages/$package'))
          .timeout(timeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final latest = decoded['latest'] as Map<String, dynamic>?;
      return latest?['version'] as String?;
    } on Object {
      // Offline or malformed responses degrade to "unknown" rather than
      // failing the whole command.
      return null;
    }
  }

  /// Closes the underlying HTTP client.
  void close() => _http.close();
}
