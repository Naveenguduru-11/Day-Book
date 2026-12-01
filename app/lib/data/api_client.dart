import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'local_store.dart';

class ApiException implements Exception {
  final int status;
  final String message;
  ApiException(this.status, this.message);
  @override String toString() => message;
}

class ApiClient {
  static const baseUrl = String.fromEnvironment('API_BASE_URL',
    defaultValue: 'http://localhost:4000/api/v1');
  final http.Client _http;
  Map<String, dynamic>? session;
  Future<void>? _refreshing;
  ApiClient({http.Client? client}) : _http = client ?? http.Client();

  Future<void> restore() async {
    final value = await EncryptedLedgerStore.secure.read(key: 'daybook_session');
    if (value != null) session = Map<String, dynamic>.from(jsonDecode(value) as Map);
  }
  Future<void> setSession(Map<String, dynamic>? value) async {
    session = value;
    if (value == null) {
      await EncryptedLedgerStore.secure.delete(key: 'daybook_session');
    } else {
      await EncryptedLedgerStore.secure.write(key: 'daybook_session', value: jsonEncode(value));
    }
  }
  Future<dynamic> request(String method, String path,
      {Map<String, dynamic>? body, bool auth = true}) async {
    final response = await raw(method, path, body: body, auth: auth);
    if (response.body.isEmpty) return <String, dynamic>{};
    return jsonDecode(response.body);
  }
  Future<http.Response> raw(String method, String path,
      {Map<String, dynamic>? body, bool auth = true, bool retry = true}) async {
    final uri = Uri.parse('$baseUrl$path');
    if (!const bool.fromEnvironment('ALLOW_INSECURE_HTTP') &&
        uri.scheme != 'https' && !['localhost', '127.0.0.1', '10.0.2.2', '::1'].contains(uri.host)) {
      throw ApiException(0, 'Use an HTTPS API URL for a deployed server.');
    }
    final request = http.Request(method, uri);
    request.headers['Content-Type'] = 'application/json';
    if (auth && session?['accessToken'] != null) {
      request.headers['Authorization'] = 'Bearer ${session!['accessToken']}';
    }
    if (body != null) request.body = jsonEncode(body);
    final response = await _http.send(request).then(http.Response.fromStream)
      .timeout(const Duration(seconds: 20));
    if (response.statusCode == 401 && auth && retry && session?['refreshToken'] != null) {
      _refreshing ??= _refreshTokens();
      try { await _refreshing; } finally { _refreshing = null; }
      return raw(method, path, body: body, auth: auth, retry: false);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String message = 'Request failed (${response.statusCode}). Please try again.';
      try {
        final decoded = jsonDecode(response.body) as Map;
        final details = decoded['error'];
        message = (decoded['message'] ?? (details is Map ? details['message'] : details) ?? message).toString();
      } catch (_) { /* Do not expose HTML error responses. */ }
      throw ApiException(response.statusCode, message);
    }
    return response;
  }
  Future<void> _refreshTokens() async {
    final result = await request('POST', '/auth/refresh',
      body: {'refreshToken': session!['refreshToken']}, auth: false) as Map;
    await setSession({...session!, ...Map<String, dynamic>.from(result)});
  }
  void close() => _http.close();
}
