import 'dart:math';

typedef Row = Map<String, dynamic>;

/// One incoming call, already parsed. [m] holds the route's regex match.
class DemoReq {
  DemoReq(this.method, this.path, this.query, this.body, this.m);
  final String method;
  final String path;
  final Map<String, String> query;
  final dynamic body;
  final RegExpMatch m;

  Row get json => (body is Map) ? Map<String, dynamic>.from(body as Map) : <String, dynamic>{};
  String g(int i) => m.group(i)!;
  int get page => int.tryParse(query['page'] ?? '') ?? 1;
  int get pageSize => int.tryParse(query['pageSize'] ?? '') ?? 15;
  String get search => (query['search'] ?? '').toLowerCase();
}

/// Throw to answer with an error, exactly like the real API ({error: msg}).
class DemoError implements Exception {
  DemoError(this.message, [this.status = 400]);
  final String message;
  final int status;
}

typedef DemoHandler = dynamic Function(DemoReq r);

class DemoRoute {
  DemoRoute(this.method, String pattern, this.handler) : re = RegExp('^$pattern\$');
  final String method;
  final RegExp re;
  final DemoHandler handler;
}

/// In-memory tables shared by every demo handler. Reset on page reload.
class DemoDb {
  DemoDb._();
  static final DemoDb I = DemoDb._();

  final Map<String, List<Row>> _t = {};
  final _rnd = Random(7);
  int _seq = 100;

  List<Row> table(String name) => _t.putIfAbsent(name, () => <Row>[]);

  void seed(String name, List<Row> rows) => table(name)..clear()..addAll(rows);

  String newId() => 'demo-${(_seq++).toRadixString(36)}${_rnd.nextInt(9999).toRadixString(36)}';

  String now() => DateTime.now().toUtc().toIso8601String();

  Row? byId(String name, Object? id) {
    for (final r in table(name)) {
      if (r['id'] == id) return r;
    }
    return null;
  }

  Row insert(String name, Row row) {
    final r = {'id': newId(), 'created_at': now(), 'updated_at': now(), ...row};
    table(name).insert(0, r);
    return r;
  }

  Row update(String name, Object? id, Row patch) {
    final r = byId(name, id);
    if (r == null) throw DemoError('Not found', 404);
    r.addAll(patch);
    r['updated_at'] = now();
    return r;
  }

  void remove(String name, Object? id) => table(name).removeWhere((r) => r['id'] == id);

  /// Standard list response: {items, total} with search over [searchIn], equality filters and paging.
  Map<String, dynamic> paged(DemoReq r, List<Row> rows, {List<String> searchIn = const ['name'], List<String> filters = const []}) {
    var out = rows.where((row) {
      if (r.search.isNotEmpty && !searchIn.any((k) => '${_dig(row, k)}'.toLowerCase().contains(r.search))) return false;
      for (final f in filters) {
        final v = r.query[f];
        if (v != null && v.isNotEmpty && '${_dig(row, f)}' != v) return false;
      }
      return true;
    }).toList();
    final total = out.length;
    final start = ((r.page - 1) * r.pageSize).clamp(0, total);
    out = out.skip(start).take(r.pageSize).toList();
    return {'items': out, 'total': total};
  }

  dynamic _dig(Row row, String key) {
    dynamic cur = row;
    for (final part in key.split('.')) {
      cur = cur is Map ? cur[part] : null;
    }
    return cur;
  }
}
