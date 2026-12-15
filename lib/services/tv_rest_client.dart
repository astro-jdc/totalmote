import 'dart:convert';
import 'dart:io';

import '../utils/app_logger.dart';

/// Minimal HTTP client for the REST side of a TV API.
///
/// Modern Samsung sets (2021+) ignore the WebSocket `ed.apps.launch` event and
/// only launch applications through `POST /api/v2/applications/<appId>`, so the
/// WebSocket service needs a REST path alongside the socket.
class TvRestClient {
  final bool ignoreSslCert;
  final Duration timeout;

  TvRestClient({
    this.ignoreSslCert = false,
    this.timeout = const Duration(seconds: 5),
  });

  /// Returns the decoded response body on success, or null on any failure.
  Future<Map<String, dynamic>?> get(Uri uri) => _send('GET', uri);

  /// Returns the decoded response body on success, or null on any failure.
  Future<Map<String, dynamic>?> post(Uri uri, {Map<String, dynamic>? body}) =>
      _send('POST', uri, body: body);

  Future<Map<String, dynamic>?> _send(
    String method,
    Uri uri, {
    Map<String, dynamic>? body,
  }) async {
    final client = _createClient();

    try {
      final request = await client.openUrl(method, uri).timeout(timeout);

      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }

      final response = await request.close().timeout(timeout);
      final payload = await response.transform(utf8.decoder).join();

      if (response.statusCode < 200 || response.statusCode >= 300) {
        logger.w('$method $uri failed: HTTP ${response.statusCode} $payload');
        return null;
      }

      logger.d('$method $uri -> ${response.statusCode}');
      if (payload.isEmpty) return <String, dynamic>{};

      final decoded = jsonDecode(payload);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (e) {
      logger.w('$method $uri failed: $e');
      return null;
    } finally {
      client.close();
    }
  }

  HttpClient _createClient() {
    final client = HttpClient()..connectionTimeout = timeout;
    if (ignoreSslCert) {
      client.badCertificateCallback = (_, _, _) => true;
    }
    return client;
  }
}
