import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../demo/demo_client.dart';
import '../config/app_config.dart';
import 'api_exception.dart';

/// REST client for the Node API. Attaches the Supabase access token to every call.
class ApiClient {
  ApiClient({http.Client? client})
      : _http = client ?? (AppConfig.demoMode ? DemoHttpClient() : http.Client()),
        _noAuth = AppConfig.demoMode || client != null;
  final http.Client _http;

  /// Demo mode and injected clients (tests, previews) have no Supabase session to attach.
  final bool _noAuth;

  Map<String, String> get _headers {
    final token = _noAuth ? null : Supabase.instance.client.auth.currentSession?.accessToken;
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v != null && v.toString().isNotEmpty) q[k] = v.toString();
    });
    return Uri.parse('${AppConfig.apiBaseUrl}$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) => _send(() => _http.get(_uri(path, query), headers: _headers));
  Future<dynamic> post(String path, [Object? body]) => _send(() => _http.post(_uri(path), headers: _headers, body: jsonEncode(body ?? {})));
  Future<dynamic> put(String path, Object body) => _send(() => _http.put(_uri(path), headers: _headers, body: jsonEncode(body)));
  Future<dynamic> patch(String path, Object body) => _send(() => _http.patch(_uri(path), headers: _headers, body: jsonEncode(body)));
  Future<dynamic> delete(String path) => _send(() => _http.delete(_uri(path), headers: _headers));

  Future<dynamic> upload(String path, PlatformFile file) async {
    final headers = Map<String, String>.from(_headers)..remove('Content-Type');
    final req = http.MultipartRequest('POST', _uri(path))
      ..headers.addAll(headers)
      ..files.add(http.MultipartFile.fromBytes('file', file.bytes!, filename: file.name));
    return _send(() async => http.Response.fromStream(await _http.send(req)));
  }

  Future<dynamic> _send(Future<http.Response> Function() call) async {
    final http.Response res;
    try {
      res = await call().timeout(const Duration(seconds: 30));
    } on Exception {
      throw ApiException('Cannot reach the server. Check your connection and try again.');
    }
    if (res.statusCode == 204 || res.body.isEmpty) return null;
    dynamic body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      body = null;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return body;
    final msg = body is Map && body['error'] is String ? body['error'] as String : 'Request failed (${res.statusCode})';
    throw ApiException(msg, status: res.statusCode);
  }
}
