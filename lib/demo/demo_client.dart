import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'demo_db.dart';
import 'handlers/operations.dart';
import 'handlers/people.dart';
import 'handlers/production.dart';

/// Stands in for the network when the app runs with --dart-define=DEMO_MODE=true.
/// Answers the same REST paths as the Node API from in-memory tables. Delete lib/demo to remove it.
class DemoHttpClient extends http.BaseClient {
  static bool _seeded = false;

  DemoHttpClient() {
    if (!_seeded) {
      _seeded = true;
      _seedAll();
    }
    _routes = [...peopleRoutes(), ...productionRoutes(), ...operationsRoutes()];
  }

  static void _seedAll() {
    seedPeople();
    seedProduction();
    seedOperations();
  }
  late final List<DemoRoute> _routes;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final method = request.method.toUpperCase();
    var path = request.url.path;
    const base = '/api/v1';
    final at = path.indexOf(base);
    if (at >= 0) path = path.substring(at + base.length);
    dynamic body;
    if (request is http.Request) {
      if (request.body.isNotEmpty) {
        try { body = jsonDecode(request.body); } catch (_) { body = null; }
      }
    } else if (request is http.MultipartRequest) {
      final raw = utf8.decode(await request.finalize().toBytes(), allowMalformed: true);
      final name = RegExp(r'filename="([^"]*)"').firstMatch(raw)?.group(1) ?? 'file';
      body = {'file_name': name, 'file': name};
    }
    try {
      for (final route in _routes) {
        if (route.method != method) continue;
        final m = route.re.firstMatch(path);
        if (m == null) continue;
        final out = route.handler(DemoReq(method, path, request.url.queryParameters, body, m));
        return _reply(out == null ? 204 : (method == 'POST' ? 201 : 200), out);
      }
      return _reply(404, {'error': 'Demo mode: $method $path is not available in the demo.'});
    } on DemoError catch (e) {
      return _reply(e.status, {'error': e.message});
    }
  }

  http.StreamedResponse _reply(int status, dynamic body) {
    final bytes = body == null ? <int>[] : utf8.encode(jsonEncode(body));
    return http.StreamedResponse(Stream.value(bytes), status, headers: {'content-type': 'application/json'});
  }
}
