import 'api_client.dart';

/// Small reference-data fetchers used by forms and dropdowns.
class Lookups {
  Lookups(this._api);
  final ApiClient _api;

  Future<List<Map<String, dynamic>>> _items(String path, [Map<String, dynamic>? q]) async {
    final res = await _api.get(path, query: {'pageSize': 100, ...?q}) as Map<String, dynamic>;
    return (res['items'] as List).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> roles() async => ((await _api.get('/access/roles')) as List).cast<Map<String, dynamic>>();
  Future<List<Map<String, dynamic>>> departments() => _items('/org/departments');
  Future<List<Map<String, dynamic>>> designations() => _items('/org/designations');
  Future<List<Map<String, dynamic>>> employees() => _items('/employees');
}
