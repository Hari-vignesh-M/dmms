import '../demo_db.dart';
import '../demo_ids.dart';

// Production side of the demo: projects, videos (+pipeline), shoots, editing workload, delivery,
// coordinator board and Meta marketing. Mirrors backend/src/modules/{projects,videos,shoots,editing,
// delivery,coordinator,meta}. Tables use the Postgres names (client_projects is called 'projects').

DemoDb get _db => DemoDb.I;

const _stages = [
  'planning',
  'shoot_scheduled',
  'shooting_in_progress',
  'raw_footage_uploaded',
  'editing_assigned',
  'editing_in_progress',
  'internal_review',
  'client_review',
  'changes_requested',
  'approved',
  'delivered',
];
const _finished = ['approved', 'delivered'];
const _activeEditing = ['editing_assigned', 'editing_in_progress', 'internal_review', 'changes_requested'];

// ───────────────────────── helpers ─────────────────────────

String _ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _today() => _ymd(DateTime.now());
String _off(int days) => _ymd(DateTime.now().add(Duration(days: days)));
String _ago(int days, [int hours = 0]) => DateTime.now().toUtc().subtract(Duration(days: days, hours: hours)).toIso8601String();
String _nowIso() => DateTime.now().toUtc().toIso8601String();

Map<String, dynamic> _page(DemoReq r, List<Row> rows, List<String> searchIn, List<String> filters) =>
    {..._db.paged(r, rows, searchIn: searchIn, filters: filters), 'page': r.page, 'pageSize': r.pageSize};

int _cmp(Object? a, Object? b) => '${a ?? ''}'.compareTo('${b ?? ''}');

Row _clientRef(Object? id) {
  final c = _db.byId('clients', id);
  final name = c == null ? 'Unknown client' : (c['business_name'] ?? c['display_name'] ?? c['name'] ?? c['company_name'] ?? 'Client');
  return {'id': id, 'business_name': name};
}

Row? _clientRefOrNull(Object? id) => id == null ? null : _clientRef(id);

Row? _empRef(Object? id) {
  if (id == null) return null;
  final e = _db.byId('employees', id);
  return {'id': id, 'full_name': e?['full_name'] ?? 'Unknown employee'};
}

Row? _projRef(Object? id) {
  if (id == null) return null;
  final p = _db.byId('projects', id);
  return {'id': id, 'name': p?['name'] ?? 'Unknown project'};
}

Row _userRef() => {'email': _db.byId('employees', D.e1)?['email'] ?? 'admin@demo.com'};

Row _pick(Row b, List<String> keys) {
  final out = <String, dynamic>{};
  for (final k in keys) {
    if (!b.containsKey(k)) continue;
    final v = b[k];
    out[k] = v is String ? v.trim() : v;
  }
  return out;
}

void _strict(Row b, List<String> allowed) {
  for (final k in b.keys) {
    if (!allowed.contains(k)) throw DemoError('Unrecognized key: $k');
  }
}

bool _blank(Object? v) => v == null || (v is String && v.trim().isEmpty);

void _len(Row b, String k, int min, int max, {bool required = false}) {
  final v = b[k];
  if (_blank(v)) {
    if (required) throw DemoError('$k is required');
    return;
  }
  if (v is! String) throw DemoError('$k must be text');
  final n = v.trim().length;
  if (n < min) throw DemoError('$k must be at least $min characters');
  if (n > max) throw DemoError('$k must be at most $max characters');
}

void _date(Row b, String k, {bool required = false}) {
  final v = b[k];
  if (_blank(v)) {
    if (required) throw DemoError('$k is required');
    return;
  }
  if (v is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v.trim())) throw DemoError('Invalid date for $k');
}

void _url(Row b, String k, {bool required = false}) {
  final v = b[k];
  if (_blank(v)) {
    if (required) throw DemoError('$k is required');
    return;
  }
  final u = v is String ? Uri.tryParse(v.trim()) : null;
  if (u == null || !(u.scheme == 'http' || u.scheme == 'https') || u.host.isEmpty) throw DemoError('Invalid URL for $k');
}

void _enum(Row b, String k, List<String> allowed) {
  final v = b[k];
  if (v == null) return;
  if (!allowed.contains(v)) throw DemoError('Invalid $k');
}

void _int(Row b, String k, int min, int max) {
  final v = b[k];
  if (v == null) return;
  if (v is! num || v != v.truncate()) throw DemoError('$k must be a whole number');
  if (v < min || v > max) throw DemoError('$k must be between $min and $max');
}

void _ref(String table, Object? id, String label) {
  if (_db.byId(table, id) == null) throw DemoError('$label not found', 404);
}

void _order(Row b, String a, String z) {
  final s = b[a], e = b[z];
  if (!_blank(s) && !_blank(e) && '$e'.compareTo('$s') < 0) throw DemoError('End date must be on or after start date');
}

Row _need(String table, String id, String label) {
  final r = _db.byId(table, id);
  if (r == null) throw DemoError('$label not found', 404);
  return r;
}

num _n(Object? v) => v is num ? v : (num.tryParse('${v ?? 0}') ?? 0);

// ───────────────────────── videos ─────────────────────────

Row _videoView(Row v) => {
      ...v,
      'client': _clientRefOrNull(v['client_id']),
      'project': _projRef(v['project_id']),
      'assignments': [
        for (final a in _db.table('video_assignments').where((a) => a['video_id'] == v['id']))
          {'id': a['id'], 'role': a['role'], 'employee': _empRef(a['employee_id'])},
      ],
    };

Row _stageEffects(Row v, String to) {
  final u = <String, dynamic>{};
  switch (to) {
    case 'raw_footage_uploaded':
      u['upload_date'] = _today();
    case 'editing_in_progress':
      if (v['editing_start_date'] == null) u['editing_start_date'] = _today();
    case 'internal_review':
      u['editing_completed_date'] = v['editing_completed_date'] ?? _today();
    case 'client_review':
      u['client_review_date'] = _today();
    case 'changes_requested':
      u['revision_count'] = ((v['revision_count'] as num?) ?? 0).toInt() + 1;
      u['editing_completed_date'] = null;
    case 'delivered':
      u['delivery_date'] = _today();
  }
  u['stage'] = to;
  return u;
}

void _hist(String videoId, Object? from, String to, String? note) {
  _db.insert('video_stage_history', {'video_id': videoId, 'from_stage': from, 'to_stage': to, 'note': note, 'changed_by': D.e1});
}

void _applyStage(String id, String to, {String? note}) {
  final v = _need('videos', id, 'Video');
  if (!_stages.contains(to)) throw DemoError('Unknown stage');
  if (v['stage'] == to) return;
  final from = v['stage'];
  _db.update('videos', id, _stageEffects(v, to));
  _hist(id, from, to, note);
}

dynamic _videosList(DemoReq r) {
  var rows = List<Row>.from(_db.table('videos'));
  final emp = r.query['employee_id'] ?? '', role = r.query['role'] ?? '';
  if (emp.isNotEmpty || role.isNotEmpty) {
    final ids = _db
        .table('video_assignments')
        .where((a) => (emp.isEmpty || a['employee_id'] == emp) && (role.isEmpty || a['role'] == role))
        .map((a) => a['video_id'])
        .toSet();
    rows = rows.where((v) => ids.contains(v['id'])).toList();
  }
  rows.sort((a, b) => _cmp(b['created_at'], a['created_at']));
  return _page(r, [for (final v in rows) _videoView(v)], ['title'], ['project_id', 'client_id', 'stage']);
}

const _videoDateKeys = ['expected_delivery_date', 'editing_deadline', 'editing_start_date', 'editing_completed_date', 'client_review_date'];

dynamic _videoCreate(DemoReq r) {
  final b = r.json;
  if (_blank(b['project_id'])) throw DemoError('project_id is required');
  _len(b, 'title', 2, 160, required: true);
  _date(b, 'expected_delivery_date');
  _date(b, 'editing_deadline');
  _url(b, 'raw_footage_link');
  final project = _need('projects', '${b['project_id']}', 'Project');
  final row = _db.insert('videos', {
    'project_id': project['id'],
    'client_id': project['client_id'],
    'shoot_id': null,
    'title': (b['title'] as String).trim(),
    'stage': 'planning',
    'expected_delivery_date': _blank(b['expected_delivery_date']) ? null : b['expected_delivery_date'],
    'editing_deadline': _blank(b['editing_deadline']) ? null : b['editing_deadline'],
    'editing_start_date': null,
    'editing_completed_date': null,
    'client_review_date': null,
    'upload_date': null,
    'delivery_date': null,
    'raw_footage_link': _blank(b['raw_footage_link']) ? null : (b['raw_footage_link'] as String).trim(),
    'final_video_link': null,
    'revision_count': 0,
  });
  _hist(row['id'] as String, null, 'planning', 'Video created');
  return _videoView(row);
}

dynamic _videoUpdate(DemoReq r) {
  final id = r.g(1);
  final b = r.json;
  const keys = [..._videoDateKeys, 'title', 'raw_footage_link', 'final_video_link'];
  _strict(b, keys);
  _need('videos', id, 'Video');
  if (b.containsKey('title')) _len(b, 'title', 2, 160, required: true);
  for (final k in _videoDateKeys) {
    _date(b, k);
  }
  _url(b, 'raw_footage_link');
  _url(b, 'final_video_link');
  final patch = _pick(b, keys);
  for (final k in patch.keys.toList()) {
    if (_blank(patch[k])) patch[k] = null;
  }
  return _videoView(_db.update('videos', id, patch));
}

dynamic _videoStage(DemoReq r) {
  final id = r.g(1);
  final b = r.json;
  if (!_stages.contains(b['stage'])) throw DemoError('Invalid stage');
  _len(b, 'note', 0, 500);
  _need('videos', id, 'Video');
  final note = _blank(b['note']) ? null : (b['note'] as String).trim();
  _applyStage(id, b['stage'] as String, note: note);
  return _videoView(_db.byId('videos', id)!);
}

dynamic _videoAssign(DemoReq r) {
  final id = r.g(1);
  _need('videos', id, 'Video');
  final list = r.json['assignments'];
  if (list is! List) throw DemoError('assignments must be a list');
  if (list.length > 30) throw DemoError('Too many assignments');
  final seen = <String>{};
  final rows = <Row>[];
  for (final a in list) {
    if (a is! Map) throw DemoError('Invalid assignment');
    final emp = a['employee_id'], role = a['role'];
    if (emp is! String || emp.isEmpty) throw DemoError('employee_id is required');
    if (!['cameraman', 'editor', 'coordinator'].contains(role)) throw DemoError('Invalid role');
    if (seen.add('$emp:$role')) rows.add({'video_id': id, 'employee_id': emp, 'role': role});
  }
  _db.table('video_assignments').removeWhere((a) => a['video_id'] == id);
  for (final row in rows) {
    _db.insert('video_assignments', row);
  }
  return {'count': rows.length};
}

dynamic _videoDelete(DemoReq r) {
  final id = r.g(1);
  final v = _need('videos', id, 'Video');
  if (_finished.contains(v['stage'])) throw DemoError('Approved or delivered videos cannot be deleted', 409);
  _purgeVideo(id);
  return null;
}

void _purgeVideo(String id) {
  _db.remove('videos', id);
  _db.table('video_assignments').removeWhere((a) => a['video_id'] == id);
  _db.table('video_stage_history').removeWhere((a) => a['video_id'] == id);
  _db.table('video_uploads').removeWhere((a) => a['video_id'] == id);
  _db.table('client_feedback').removeWhere((a) => a['video_id'] == id);
}

dynamic _videoHistory(DemoReq r) {
  final rows = _db.table('video_stage_history').where((h) => h['video_id'] == r.g(1)).toList()..sort((a, b) => _cmp(b['created_at'], a['created_at']));
  return [
    for (final h in rows)
      {'id': h['id'], 'from_stage': h['from_stage'], 'to_stage': h['to_stage'], 'note': h['note'], 'created_at': h['created_at'], 'by': _userRef()},
  ];
}

// ───────────────────────── projects ─────────────────────────

Row _projectView(Row p) {
  final mine = _db.table('videos').where((v) => v['project_id'] == p['id']).toList();
  final done = mine.where((v) => _finished.contains(v['stage'])).length;
  return {...p, 'client': _clientRefOrNull(p['client_id']), 'videos_total': mine.length, 'videos_completed': done, 'videos_pending': mine.length - done};
}

void _projectCheck(Row b) {
  if (_blank(b['client_id'])) throw DemoError('client_id is required');
  _len(b, 'name', 2, 160, required: true);
  _date(b, 'period_start');
  _date(b, 'period_end');
  _int(b, 'videos_planned', 0, 1000);
  _enum(b, 'status', ['active', 'on_hold', 'completed', 'cancelled']);
  _order(b, 'period_start', 'period_end');
}

const _projectKeys = ['client_id', 'name', 'period_start', 'period_end', 'videos_planned', 'status'];

dynamic _projectsList(DemoReq r) {
  final rows = List<Row>.from(_db.table('projects'))..sort((a, b) => _cmp(b['created_at'], a['created_at']));
  return _page(r, [for (final p in rows) _projectView(p)], ['name'], ['client_id', 'status']);
}

dynamic _projectCreate(DemoReq r) {
  final b = r.json;
  _projectCheck(b);
  final d = _pick(b, _projectKeys);
  final row = _db.insert('projects', {
    'period_start': null,
    'period_end': null,
    'videos_planned': 0,
    'status': 'active',
    ...d,
  });
  return _projectView(row);
}

dynamic _projectUpdate(DemoReq r) {
  final id = r.g(1);
  final cur = _need('projects', id, 'project');
  final patch = _pick(r.json, _projectKeys);
  _projectCheck({...cur, ...patch});
  return _projectView(_db.update('projects', id, patch));
}

dynamic _projectDelete(DemoReq r) {
  final id = r.g(1);
  _need('projects', id, 'project');
  for (final v in _db.table('videos').where((v) => v['project_id'] == id).map((v) => v['id'] as String).toList()) {
    _purgeVideo(v);
  }
  for (final s in _db.table('shoots')) {
    if (s['project_id'] == id) s['project_id'] = null;
  }
  _db.remove('projects', id);
  return null;
}

// ───────────────────────── shoots ─────────────────────────

Row _shootView(Row s) => {
      ...s,
      'client': _clientRefOrNull(s['client_id']),
      'project': _projRef(s['project_id']),
      'cameraman': _empRef(s['cameraman_id']),
    };

const _shootKeys = ['client_id', 'project_id', 'cameraman_id', 'shoot_date', 'location', 'description', 'planned_videos', 'notes'];

void _shootCheck(Row b, {bool full = true}) {
  if (full) {
    if (_blank(b['client_id'])) throw DemoError('client_id is required');
    _date(b, 'shoot_date', required: true);
  } else if (b.containsKey('shoot_date')) {
    _date(b, 'shoot_date', required: true);
  }
  _len(b, 'location', 0, 200);
  _len(b, 'description', 0, 1000);
  _len(b, 'notes', 0, 1000);
  _int(b, 'planned_videos', 0, 500);
  if (!_blank(b['client_id'])) _ref('clients', b['client_id'], 'Client');
}

dynamic _shootsList(DemoReq r) {
  var rows = List<Row>.from(_db.table('shoots'));
  final from = r.query['from'] ?? '', to = r.query['to'] ?? '';
  rows = rows.where((s) => (from.isEmpty || '${s['shoot_date']}'.compareTo(from) >= 0) && (to.isEmpty || '${s['shoot_date']}'.compareTo(to) <= 0)).toList();
  rows.sort((a, b) => _cmp(b['shoot_date'], a['shoot_date']));
  return _page(r, [for (final s in rows) _shootView(s)], ['location', 'description'], ['client_id', 'cameraman_id', 'status']);
}

dynamic _shootCreate(DemoReq r) {
  final b = r.json;
  _shootCheck(b);
  final row = _db.insert('shoots', {
    'project_id': null,
    'cameraman_id': null,
    'location': null,
    'description': null,
    'notes': null,
    'planned_videos': 0,
    'actual_videos': 0,
    'status': 'scheduled',
    ..._pick(b, _shootKeys),
  });
  return _shootView(row);
}

dynamic _shootUpdate(DemoReq r) {
  final id = r.g(1);
  _need('shoots', id, 'Shoot');
  final b = r.json;
  _strict(b, _shootKeys);
  _shootCheck(b, full: false);
  return _shootView(_db.update('shoots', id, _pick(b, _shootKeys)));
}

dynamic _shootProgress(DemoReq r) {
  final id = r.g(1);
  _need('shoots', id, 'Shoot');
  final b = r.json;
  _strict(b, ['status', 'actual_videos', 'notes']);
  _enum(b, 'status', ['scheduled', 'in_progress', 'completed', 'cancelled']);
  _int(b, 'actual_videos', 0, 500);
  _len(b, 'notes', 0, 1000);
  return _shootView(_db.update('shoots', id, _pick(b, ['status', 'actual_videos', 'notes'])));
}

dynamic _shootDelete(DemoReq r) {
  final id = r.g(1);
  _need('shoots', id, 'Shoot');
  _db.remove('shoots', id);
  _db.table('video_uploads').removeWhere((u) => u['shoot_id'] == id);
  for (final v in _db.table('videos')) {
    if (v['shoot_id'] == id) v['shoot_id'] = null;
  }
  return null;
}

dynamic _uploadsList(DemoReq r) {
  final rows = _db.table('video_uploads').where((u) => u['shoot_id'] == r.g(1)).toList()..sort((a, b) => _cmp(b['uploaded_at'], a['uploaded_at']));
  return [
    for (final u in rows)
      {
        'id': u['id'],
        'file_name': u['file_name'],
        'storage_link': u['storage_link'],
        'uploaded_at': u['uploaded_at'],
        'video': u['video_id'] == null ? null : {'id': u['video_id'], 'title': _db.byId('videos', u['video_id'])?['title'] ?? 'Video'},
        'by': _userRef(),
      },
  ];
}

dynamic _uploadCreate(DemoReq r) {
  final shoot = _need('shoots', r.g(1), 'Shoot');
  final b = r.json;
  _len(b, 'file_name', 1, 200, required: true);
  _url(b, 'storage_link', required: true);
  final videoId = _blank(b['video_id']) ? null : '${b['video_id']}';
  if (videoId != null) {
    final v = _need('videos', videoId, 'Video');
    if (v['client_id'] != shoot['client_id']) throw DemoError('That video belongs to a different client');
  }
  final name = (b['file_name'] as String).trim(), link = (b['storage_link'] as String).trim();
  final row = _db.insert('video_uploads', {'shoot_id': shoot['id'], 'video_id': videoId, 'file_name': name, 'storage_link': link, 'uploaded_at': _nowIso()});
  if (videoId != null) {
    _db.update('videos', videoId, {'raw_footage_link': link, 'shoot_id': shoot['id']});
    _applyStage(videoId, 'raw_footage_uploaded', note: 'Raw footage uploaded: $name');
  }
  return {'id': row['id'], 'file_name': name, 'storage_link': link, 'uploaded_at': row['uploaded_at']};
}

dynamic _uploadDelete(DemoReq r) {
  final u = _db.table('video_uploads').where((u) => u['id'] == r.g(2) && u['shoot_id'] == r.g(1)).firstOrNull;
  if (u == null) throw DemoError('Upload not found', 404);
  _db.remove('video_uploads', u['id']);
  return null;
}

// ───────────────────────── editing ─────────────────────────

dynamic _workload(DemoReq r) {
  final by = <String, Map<String, dynamic>>{};
  final today = _today();
  for (final a in _db.table('video_assignments').where((a) => a['role'] == 'editor')) {
    final v = _db.byId('videos', a['video_id']);
    final emp = _empRef(a['employee_id']);
    if (v == null || emp == null) continue;
    final e = by.putIfAbsent('${emp['id']}', () => {'employee_id': emp['id'], 'name': emp['full_name'], 'total': 0, 'active': 0, 'overdue': 0, 'completed': 0, 'revisions': 0});
    e['total'] = (e['total'] as int) + 1;
    final stage = v['stage'];
    if (_activeEditing.contains(stage)) e['active'] = (e['active'] as int) + 1;
    if (_finished.contains(stage)) e['completed'] = (e['completed'] as int) + 1;
    final dl = v['editing_deadline'];
    if (dl != null && '$dl'.compareTo(today) < 0 && !['client_review', 'approved', 'delivered'].contains(stage)) e['overdue'] = (e['overdue'] as int) + 1;
    e['revisions'] = (e['revisions'] as int) + ((v['revision_count'] as num?) ?? 0).toInt();
  }
  final out = by.values.toList()
    ..sort((x, y) {
      final c = (y['active'] as int).compareTo(x['active'] as int);
      return c != 0 ? c : '${x['name']}'.compareTo('${y['name']}');
    });
  return out;
}

// ───────────────────────── delivery ─────────────────────────

String _approval(Object? stage) {
  if (_finished.contains(stage)) return 'approved';
  if (stage == 'client_review') return 'under_review';
  if (stage == 'changes_requested') return 'rejected';
  return 'pending';
}

bool _overdue(Row v, String today) {
  final due = v['expected_delivery_date'];
  return due != null && '$due'.compareTo(today) < 0 && !_finished.contains(v['stage']);
}

dynamic _deliverySummary(DemoReq r) {
  final today = _today();
  final weekEnd = _off(7);
  final month = today.substring(0, 7);
  var pending = 0, overdue = 0, dueWeek = 0, awaiting = 0, changes = 0, deliveredMonth = 0;
  for (final v in _db.table('videos')) {
    if (v['stage'] == 'delivered') {
      if ('${v['delivery_date'] ?? ''}'.startsWith(month)) deliveredMonth++;
      continue;
    }
    pending++;
    if (v['stage'] == 'client_review') awaiting++;
    if (v['stage'] == 'changes_requested') changes++;
    final due = v['expected_delivery_date'];
    if (due != null && !_finished.contains(v['stage'])) {
      if ('$due'.compareTo(today) < 0) {
        overdue++;
      } else if ('$due'.compareTo(weekEnd) <= 0) {
        dueWeek++;
      }
    }
  }
  return {'pending': pending, 'overdue': overdue, 'dueThisWeek': dueWeek, 'awaitingClient': awaiting, 'changesRequested': changes, 'deliveredThisMonth': deliveredMonth};
}

dynamic _deliveryList(DemoReq r) {
  final today = _today();
  var rows = List<Row>.from(_db.table('videos'));
  if (r.query['overdue'] == '1') rows = rows.where((v) => _overdue(v, today)).toList();
  if (r.query['awaiting_client'] == '1') rows = rows.where((v) => v['stage'] == 'client_review').toList();
  if (r.query['open'] == '1') rows = rows.where((v) => v['stage'] != 'delivered').toList();
  final coord = r.query['coordinator_id'] ?? '';
  if (coord.isNotEmpty) {
    final ids = _db.table('video_assignments').where((a) => a['employee_id'] == coord && a['role'] == 'coordinator').map((a) => a['video_id']).toSet();
    rows = rows.where((v) => ids.contains(v['id'])).toList();
  }
  rows.sort((a, b) {
    final x = a['expected_delivery_date'], y = b['expected_delivery_date'];
    if (x == null && y == null) return 0;
    if (x == null) return 1;
    if (y == null) return -1;
    return _cmp(x, y);
  });
  return _page(r, [for (final v in rows) {..._videoView(v), 'approval_status': _approval(v['stage'])}], ['title'], ['client_id', 'stage']);
}

dynamic _deliveryOne(DemoReq r) {
  final v = _need('videos', r.g(1), 'Video');
  return {..._videoView(v), 'approval_status': _approval(v['stage'])};
}

dynamic _deliveryRevisions(DemoReq r) {
  final rows = _db.table('video_stage_history').where((h) => h['video_id'] == r.g(1) && h['to_stage'] == 'changes_requested').toList()
    ..sort((a, b) => _cmp(b['created_at'], a['created_at']));
  return [for (final h in rows) {'id': h['id'], 'note': h['note'], 'created_at': h['created_at'], 'by': _userRef()}];
}

// ───────────────────────── coordinator ─────────────────────────

dynamic _coordClients(DemoReq r) {
  final today = _today();
  final month = today.substring(0, 7);
  final clients = _db.table('clients').where((c) => c['status'] != 'cancelled').toList()
    ..sort((a, b) => '${_clientRef(a['id'])['business_name']}'.compareTo('${_clientRef(b['id'])['business_name']}'));
  return [
    for (final c in clients)
      () {
        final id = c['id'];
        final vids = _db.table('videos').where((v) => v['client_id'] == id).toList();
        final shoots = _db.table('shoots').where((s) => s['client_id'] == id && '${s['shoot_date']}'.compareTo(today) >= 0 && s['status'] != 'cancelled').map((s) => '${s['shoot_date']}').toList()..sort();
        final fups = _db.table('follow_ups').where((f) => f['client_id'] == id && f['status'] == 'open').toList();
        return {
          'client_id': id,
          'business_name': _clientRef(id)['business_name'],
          'status': c['status'] ?? 'active',
          'videos_per_month': c['videos_per_month'] ?? 8,
          'delivered_this_month': vids.where((v) => v['stage'] == 'delivered' && '${v['delivery_date'] ?? ''}'.startsWith(month)).length,
          'total': vids.length,
          'pending': vids.where((v) => v['stage'] != 'delivered').length,
          'overdue': vids.where((v) => _overdue(v, today)).length,
          'awaiting_client': vids.where((v) => v['stage'] == 'client_review').length,
          'revisions_open': vids.where((v) => v['stage'] == 'changes_requested').length,
          'next_shoot': shoots.isEmpty ? null : shoots.first,
          'open_follow_ups': fups.length,
          'overdue_follow_ups': fups.where((f) => '${f['due_date']}'.compareTo(today) < 0).length,
        };
      }(),
  ];
}

Row _followView(Row f) => {...f, 'client': _clientRefOrNull(f['client_id']), 'assignee': _empRef(f['assigned_to'])};

dynamic _followList(DemoReq r) {
  final done = r.query['status'] == 'done';
  var rows = _db.table('follow_ups').where((f) => f['status'] == (done ? 'done' : 'open')).toList();
  if (r.query['mine'] == '1') rows = rows.where((f) => f['assigned_to'] == D.e1).toList();
  rows.sort((a, b) => done ? _cmp(b['due_date'], a['due_date']) : _cmp(a['due_date'], b['due_date']));
  return _page(r, [for (final f in rows) _followView(f)], ['note'], ['client_id']);
}

dynamic _followCreate(DemoReq r) {
  final b = r.json;
  if (_blank(b['client_id'])) throw DemoError('client_id is required');
  _ref('clients', b['client_id'], 'Client');
  _date(b, 'due_date', required: true);
  _len(b, 'note', 2, 500, required: true);
  final row = _db.insert('follow_ups', {
    'client_id': b['client_id'],
    'assigned_to': _blank(b['assigned_to']) ? D.e1 : b['assigned_to'],
    'due_date': b['due_date'],
    'note': (b['note'] as String).trim(),
    'status': 'open',
    'completed_at': null,
    'created_by': D.e1,
  });
  return _followView(row);
}

dynamic _followDone(DemoReq r) {
  _need('follow_ups', r.g(1), 'Follow-up');
  return _followView(_db.update('follow_ups', r.g(1), {'status': 'done', 'completed_at': _nowIso()}));
}

dynamic _followPatch(DemoReq r) {
  final id = r.g(1);
  _need('follow_ups', id, 'Follow-up');
  final b = r.json;
  final patch = _pick(b, ['assigned_to', 'due_date', 'note', 'status']);
  if (patch.containsKey('due_date')) _date(patch, 'due_date', required: true);
  if (patch.containsKey('note')) _len(patch, 'note', 2, 500, required: true);
  _enum(patch, 'status', ['open', 'done']);
  if (patch['status'] == 'done') patch['completed_at'] = _nowIso();
  if (patch['status'] == 'open') patch['completed_at'] = null;
  return _followView(_db.update('follow_ups', id, patch));
}

dynamic _followDelete(DemoReq r) {
  _need('follow_ups', r.g(1), 'Follow-up');
  _db.remove('follow_ups', r.g(1));
  return null;
}

Row _feedbackView(Row f) => {
      ...f,
      'client': _clientRefOrNull(f['client_id']),
      'video': f['video_id'] == null ? null : {'id': f['video_id'], 'title': _db.byId('videos', f['video_id'])?['title'] ?? 'Video'},
      'by': _userRef(),
    };

dynamic _feedbackList(DemoReq r) {
  final rows = List<Row>.from(_db.table('client_feedback'))..sort((a, b) => _cmp(b['created_at'], a['created_at']));
  return _page(r, [for (final f in rows) _feedbackView(f)], ['feedback'], ['client_id']);
}

dynamic _feedbackCreate(DemoReq r) {
  final b = r.json;
  if (_blank(b['client_id'])) throw DemoError('client_id is required');
  _ref('clients', b['client_id'], 'Client');
  _len(b, 'feedback', 2, 2000, required: true);
  final revision = b['is_revision'] == true;
  final videoId = _blank(b['video_id']) ? null : '${b['video_id']}';
  if (revision && videoId == null) throw DemoError('Choose the video that needs changes');
  if (videoId != null) {
    final v = _need('videos', videoId, 'Video');
    if (v['client_id'] != b['client_id']) throw DemoError('That video belongs to a different client');
  }
  final text = (b['feedback'] as String).trim();
  final row = _db.insert('client_feedback', {'client_id': b['client_id'], 'video_id': videoId, 'feedback': text, 'is_revision': revision, 'created_by': D.e1});
  if (revision) _applyStage(videoId!, 'changes_requested', note: text);
  return _feedbackView(row);
}

// ───────────────────────── meta ─────────────────────────

Row _campaignView(Row c) => {...c, 'client': _clientRefOrNull(c['client_id']), 'assignee': _empRef(c['assigned_employee_id'])};

Row _postView(Row p) => {
      ...p,
      'client': _clientRefOrNull(p['client_id']),
      'assignee': _empRef(p['assigned_employee_id']),
      'campaign': p['campaign_id'] == null ? null : {'id': p['campaign_id'], 'name': _db.byId('meta_campaigns', p['campaign_id'])?['name'] ?? 'Campaign'},
    };

const _campaignKeys = ['client_id', 'assigned_employee_id', 'meta_business_ref', 'name', 'start_date', 'end_date', 'ad_budget', 'status', 'reach', 'impressions', 'engagement', 'leads', 'notes'];
const _postKeys = ['client_id', 'campaign_id', 'assigned_employee_id', 'platform', 'title', 'caption', 'planned_date', 'status', 'post_url'];

void _campaignCheck(Row b) {
  if (_blank(b['client_id'])) throw DemoError('client_id is required');
  _ref('clients', b['client_id'], 'Client');
  _len(b, 'name', 2, 160, required: true);
  _len(b, 'meta_business_ref', 0, 120);
  _len(b, 'notes', 0, 1000);
  _date(b, 'start_date');
  _date(b, 'end_date');
  _order(b, 'start_date', 'end_date');
  _enum(b, 'status', ['planned', 'active', 'paused', 'completed', 'cancelled']);
  final budget = b['ad_budget'];
  if (budget != null && (budget is! num || budget < 0)) throw DemoError('ad_budget must be zero or more');
  for (final k in ['reach', 'impressions', 'engagement', 'leads']) {
    _int(b, k, 0, 10000000000);
  }
}

void _postCheck(Row b) {
  if (_blank(b['client_id'])) throw DemoError('client_id is required');
  _ref('clients', b['client_id'], 'Client');
  _len(b, 'title', 2, 160, required: true);
  _len(b, 'caption', 0, 2200);
  _date(b, 'planned_date', required: true);
  _enum(b, 'platform', ['instagram', 'facebook', 'both']);
  _enum(b, 'status', ['planned', 'scheduled', 'published', 'cancelled']);
  _url(b, 'post_url');
}

dynamic _metaSummary(DemoReq r) {
  final q = r.query['month'] ?? '';
  final month = RegExp(r'^\d{4}-\d{2}$').hasMatch(q) ? q : _today().substring(0, 7);
  final cid = r.query['client_id'] ?? '';
  final cs = _db.table('meta_campaigns').where((c) => cid.isEmpty || c['client_id'] == cid).toList();
  final ps = _db.table('meta_posts').where((p) => cid.isEmpty || p['client_id'] == cid).toList();
  num sum(String k) => cs.fold<num>(0, (a, c) => a + _n(c[k]));
  final imp = sum('impressions');
  final rate = imp > 0 ? (sum('engagement') / imp * 1000).round() / 10 : 0;
  final inMonth = ps.where((p) => '${p['planned_date'] ?? ''}'.startsWith(month)).toList();
  return {
    'campaigns': cs.length,
    'activeCampaigns': cs.where((c) => c['status'] == 'active').length,
    'adBudget': sum('ad_budget'),
    'reach': sum('reach'),
    'impressions': imp,
    'engagement': sum('engagement'),
    'leads': sum('leads'),
    'engagementRate': rate,
    'postsPlanned': inMonth.length,
    'postsPublished': inMonth.where((p) => p['status'] == 'published').length,
    'byCampaign': [
      for (final c in cs.where((c) => _n(c['reach']) > 0).take(8)) {'name': c['name'], 'value': _n(c['reach'])},
    ],
  };
}

dynamic _campaignsList(DemoReq r) {
  final rows = List<Row>.from(_db.table('meta_campaigns'))..sort((a, b) => _cmp(b['created_at'], a['created_at']));
  return _page(r, [for (final c in rows) _campaignView(c)], ['name', 'meta_business_ref'], ['client_id', 'status', 'assigned_employee_id']);
}

dynamic _campaignCreate(DemoReq r) {
  final b = r.json;
  _campaignCheck(b);
  return _campaignView(_db.insert('meta_campaigns', {
    'assigned_employee_id': null,
    'meta_business_ref': null,
    'start_date': null,
    'end_date': null,
    'ad_budget': 0,
    'status': 'planned',
    'reach': 0,
    'impressions': 0,
    'engagement': 0,
    'leads': 0,
    'notes': null,
    ..._pick(b, _campaignKeys),
  }));
}

dynamic _campaignUpdate(DemoReq r) {
  final id = r.g(1);
  final cur = _need('meta_campaigns', id, 'meta_campaign');
  final patch = _pick(r.json, _campaignKeys);
  _campaignCheck({...cur, ...patch});
  return _campaignView(_db.update('meta_campaigns', id, patch));
}

dynamic _campaignDelete(DemoReq r) {
  final id = r.g(1);
  _need('meta_campaigns', id, 'meta_campaign');
  _db.remove('meta_campaigns', id);
  for (final p in _db.table('meta_posts')) {
    if (p['campaign_id'] == id) p['campaign_id'] = null;
  }
  return null;
}

dynamic _postsList(DemoReq r) {
  final rows = List<Row>.from(_db.table('meta_posts'))..sort((a, b) => _cmp(a['planned_date'], b['planned_date']));
  return _page(r, [for (final p in rows) _postView(p)], ['title', 'caption'], ['client_id', 'status', 'platform', 'campaign_id']);
}

dynamic _postCreate(DemoReq r) {
  final b = r.json;
  _postCheck(b);
  return _postView(_db.insert('meta_posts', {
    'campaign_id': null,
    'assigned_employee_id': null,
    'platform': 'instagram',
    'caption': null,
    'status': 'planned',
    'post_url': null,
    'published_at': null,
    ..._pick(b, _postKeys),
  }));
}

dynamic _postUpdate(DemoReq r) {
  final id = r.g(1);
  final cur = _need('meta_posts', id, 'meta_post');
  final patch = _pick(r.json, _postKeys);
  _postCheck({...cur, ...patch});
  if (patch['status'] == 'published' && cur['published_at'] == null) patch['published_at'] = _nowIso();
  return _postView(_db.update('meta_posts', id, patch));
}

dynamic _postPublish(DemoReq r) {
  final id = r.g(1);
  _need('meta_posts', id, 'Post');
  final b = r.json;
  _url(b, 'post_url');
  final patch = <String, dynamic>{'status': 'published', 'published_at': _nowIso()};
  if (!_blank(b['post_url'])) patch['post_url'] = (b['post_url'] as String).trim();
  return _postView(_db.update('meta_posts', id, patch));
}

dynamic _postDelete(DemoReq r) {
  _need('meta_posts', r.g(1), 'meta_post');
  _db.remove('meta_posts', r.g(1));
  return null;
}

// ───────────────────────── routes ─────────────────────────

List<DemoRoute> productionRoutes() => [
      // projects
      DemoRoute('GET', r'/projects', _projectsList),
      DemoRoute('POST', r'/projects', _projectCreate),
      DemoRoute('GET', r'/projects/([^/]+)', (r) => _projectView(_need('projects', r.g(1), 'project'))),
      DemoRoute('PUT', r'/projects/([^/]+)', _projectUpdate),
      DemoRoute('DELETE', r'/projects/([^/]+)', _projectDelete),
      // videos
      DemoRoute('GET', r'/videos', _videosList),
      DemoRoute('POST', r'/videos', _videoCreate),
      DemoRoute('GET', r'/videos/([^/]+)', (r) => _videoView(_need('videos', r.g(1), 'Video'))),
      DemoRoute('PUT', r'/videos/([^/]+)', _videoUpdate),
      DemoRoute('DELETE', r'/videos/([^/]+)', _videoDelete),
      DemoRoute('PATCH', r'/videos/([^/]+)/stage', _videoStage),
      DemoRoute('GET', r'/videos/([^/]+)/history', _videoHistory),
      DemoRoute('PUT', r'/videos/([^/]+)/assignments', _videoAssign),
      // shoots
      DemoRoute('GET', r'/shoots', _shootsList),
      DemoRoute('POST', r'/shoots', _shootCreate),
      DemoRoute('GET', r'/shoots/([^/]+)', (r) => _shootView(_need('shoots', r.g(1), 'Shoot'))),
      DemoRoute('PUT', r'/shoots/([^/]+)', _shootUpdate),
      DemoRoute('PATCH', r'/shoots/([^/]+)', _shootUpdate),
      DemoRoute('DELETE', r'/shoots/([^/]+)', _shootDelete),
      DemoRoute('PATCH', r'/shoots/([^/]+)/progress', _shootProgress),
      DemoRoute('GET', r'/shoots/([^/]+)/uploads', _uploadsList),
      DemoRoute('POST', r'/shoots/([^/]+)/uploads', _uploadCreate),
      DemoRoute('DELETE', r'/shoots/([^/]+)/uploads/([^/]+)', _uploadDelete),
      // editing
      DemoRoute('GET', r'/editing/workload', _workload),
      // delivery
      DemoRoute('GET', r'/delivery', _deliveryList),
      DemoRoute('GET', r'/delivery/summary', _deliverySummary),
      DemoRoute('GET', r'/delivery/([^/]+)/revisions', _deliveryRevisions),
      DemoRoute('GET', r'/delivery/([^/]+)', _deliveryOne),
      // coordinator
      DemoRoute('GET', r'/coordinator/clients', _coordClients),
      DemoRoute('GET', r'/coordinator/follow-ups', _followList),
      DemoRoute('POST', r'/coordinator/follow-ups', _followCreate),
      DemoRoute('PATCH', r'/coordinator/follow-ups/([^/]+)/done', _followDone),
      DemoRoute('PATCH', r'/coordinator/follow-ups/([^/]+)', _followPatch),
      DemoRoute('DELETE', r'/coordinator/follow-ups/([^/]+)', _followDelete),
      DemoRoute('GET', r'/coordinator/feedback', _feedbackList),
      DemoRoute('POST', r'/coordinator/feedback', _feedbackCreate),
      // meta
      DemoRoute('GET', r'/meta/summary', _metaSummary),
      DemoRoute('GET', r'/meta/campaigns', _campaignsList),
      DemoRoute('POST', r'/meta/campaigns', _campaignCreate),
      DemoRoute('GET', r'/meta/campaigns/([^/]+)', (r) => _campaignView(_need('meta_campaigns', r.g(1), 'meta_campaign'))),
      DemoRoute('PUT', r'/meta/campaigns/([^/]+)', _campaignUpdate),
      DemoRoute('DELETE', r'/meta/campaigns/([^/]+)', _campaignDelete),
      DemoRoute('GET', r'/meta/posts', _postsList),
      DemoRoute('POST', r'/meta/posts', _postCreate),
      DemoRoute('GET', r'/meta/posts/([^/]+)', (r) => _postView(_need('meta_posts', r.g(1), 'meta_post'))),
      DemoRoute('PUT', r'/meta/posts/([^/]+)', _postUpdate),
      DemoRoute('PATCH', r'/meta/posts/([^/]+)/publish', _postPublish),
      DemoRoute('PATCH', r'/meta/posts/([^/]+)', _postUpdate),
      DemoRoute('DELETE', r'/meta/posts/([^/]+)', _postDelete),
    ];

// ───────────────────────── seed ─────────────────────────

void seedProduction() {
  final projects = <Row>[
    _proj('proj-1', D.c1, 'Festive Season Reels', -40, 20, 8, 'active', 60),
    _proj('proj-2', D.c2, 'Product Launch Series', -30, 30, 6, 'active', 50),
    _proj('proj-3', D.c3, 'Monthly Social Content', -20, 10, 12, 'active', 40),
    _proj('proj-4', D.c4, 'Brand Story Documentary', -60, 15, 4, 'active', 35),
    _proj('proj-5', D.c5, 'Restaurant Menu Shorts', -90, -5, 5, 'completed', 30),
  ];
  _db.seed('projects', projects);

  final clientOf = {for (final p in projects) p['id']: p['client_id']};
  final videos = <Row>[];
  final assigns = <Row>[];
  final hist = <Row>[];
  var seq = 0;

  void video(int n, String proj, String title, String stage, int due, {int? deadline, int rev = 0, String? shoot}) {
    final idx = _stages.indexOf(stage);
    final id = 'vid-$n';
    videos.add({
      'id': id,
      'project_id': proj,
      'client_id': clientOf[proj],
      'shoot_id': shoot,
      'title': title,
      'stage': stage,
      'expected_delivery_date': _off(due),
      'editing_deadline': deadline == null ? null : _off(deadline),
      'editing_start_date': idx >= 5 ? _off(-8) : null,
      'editing_completed_date': idx >= 6 && stage != 'changes_requested' ? _off(-3) : null,
      'client_review_date': idx >= 7 ? _off(-2) : null,
      'upload_date': idx >= 3 ? _off(-12) : null,
      'delivery_date': stage == 'delivered' ? _today() : null,
      'raw_footage_link': idx >= 3 ? 'https://drive.example.com/raw/$n' : null,
      'final_video_link': idx >= 6 ? 'https://drive.example.com/final/$n' : null,
      'revision_count': rev,
      'created_at': _ago(26 - n),
      'updated_at': _ago(1),
    });
    void as(String emp, String role) => assigns.add({'id': 'va-${seq++}', 'video_id': id, 'employee_id': emp, 'role': role, 'created_at': _ago(20), 'updated_at': _ago(20)});
    as(n.isEven ? D.e1 : D.e2, 'coordinator');
    if (idx >= 1) as(n % 3 == 0 ? D.e6 : D.e5, 'cameraman');
    if (idx >= 4) as(n.isEven ? D.e3 : D.e4, 'editor');

    final path = <String>[..._stages.sublist(0, idx + 1)];
    if (rev >= 2) {
      path
        ..removeRange(8, path.length)
        ..addAll(['changes_requested', 'editing_in_progress', 'internal_review', 'client_review', 'changes_requested']);
    }
    for (var i = 0; i < path.length; i++) {
      final to = path[i];
      hist.add({
        'id': 'vh-${hist.length}',
        'video_id': id,
        'from_stage': i == 0 ? null : path[i - 1],
        'to_stage': to,
        'note': i == 0
            ? 'Video created'
            : to == 'changes_requested'
                ? (i < 9 ? 'Client wants a faster intro and the logo colours corrected' : 'Music is too loud over the voice-over; trim the outro')
                : null,
        'changed_by': D.e1,
        'created_at': _ago(((path.length - i) * 1.5).round() + 1),
        'updated_at': _ago(1),
      });
    }
  }

  video(1, 'proj-1', 'Diwali Teaser Reel', 'planning', 21);
  video(2, 'proj-1', 'Festive Offers Walkthrough', 'shoot_scheduled', 18);
  video(3, 'proj-2', 'Product Unboxing Hero Video', 'shooting_in_progress', 14, shoot: 'shoot-2');
  video(4, 'proj-2', 'Founder Interview Cut', 'raw_footage_uploaded', 10, shoot: 'shoot-2');
  video(5, 'proj-3', 'Weekly Tips Reel - Week 49', 'editing_assigned', 6, deadline: 3);
  video(6, 'proj-3', 'Customer Story - Ayesha', 'editing_in_progress', -2, deadline: -4);
  video(7, 'proj-1', 'Festive Day 1 Highlights', 'internal_review', 4, deadline: -1, shoot: 'shoot-1');
  video(8, 'proj-4', 'Brand Story Chapter 1', 'client_review', -3);
  video(9, 'proj-4', 'Brand Story Chapter 2', 'changes_requested', 2, deadline: 5, rev: 2);
  video(10, 'proj-5', 'Winter Menu Teaser', 'approved', 1, shoot: 'shoot-5');
  video(11, 'proj-5', 'Chef Special Short', 'delivered', -6, shoot: 'shoot-5');
  video(12, 'proj-2', 'Launch Day Countdown', 'delivered', -4, shoot: 'shoot-2');

  _db.seed('videos', videos.reversed.toList());
  _db.seed('video_assignments', assigns);
  _db.seed('video_stage_history', hist);

  _db.seed('shoots', [
    _shoot('shoot-1', D.c1, 'proj-1', D.e5, -14, 'Downtown Studio', 'Festive day 1 interiors and product shots', 4, 4, 'completed', 'All planned clips captured', 40),
    _shoot('shoot-2', D.c2, 'proj-2', D.e6, 0, 'Client Warehouse', 'Launch product hero and founder interview', 3, 1, 'in_progress', 'Interview done, hero shots pending', 20),
    _shoot('shoot-3', D.c3, 'proj-3', D.e5, 3, 'Client Office', 'Customer story and tips batch', 5, 0, 'scheduled', null, 10),
    _shoot('shoot-4', D.c4, 'proj-4', D.e6, 8, 'Heritage Hall', 'Brand story chapter 3 location shoot', 2, 0, 'scheduled', 'Permission letter required', 9),
    _shoot('shoot-5', D.c5, 'proj-5', D.e5, -30, 'Restaurant Kitchen', 'Winter menu food shoot', 5, 5, 'completed', null, 45),
    _shoot('shoot-6', D.c1, 'proj-1', D.e6, -20, 'Outdoor Market', 'Street footage for festive reel', 3, 0, 'cancelled', 'Cancelled due to rain', 30),
  ]);

  _db.seed('video_uploads', [
    _upload('up-1', 'shoot-1', 'vid-7', 'festive_day1_cam_a.zip', 'https://drive.example.com/raw/7', 14),
    _upload('up-2', 'shoot-5', 'vid-10', 'winter_menu_hero_clips.zip', 'https://drive.example.com/raw/10', 28),
    _upload('up-3', 'shoot-5', 'vid-11', 'chef_special_broll.zip', 'https://drive.example.com/raw/11', 28),
    _upload('up-4', 'shoot-2', 'vid-4', 'founder_interview_raw.mp4', 'https://drive.example.com/raw/4', 0),
  ]);

  _db.seed('follow_ups', [
    _follow('fu-1', D.c1, D.e1, -2, 'Confirm festive reel storyboard with client', 'open', 8),
    _follow('fu-2', D.c2, D.e1, 1, 'Share raw footage preview of founder interview', 'open', 5),
    _follow('fu-3', D.c3, D.e2, -5, 'Chase approval on the December content calendar', 'open', 12),
    _follow('fu-4', D.c4, D.e1, 4, 'Schedule revision call for Brand Story Chapter 2', 'open', 3),
    _follow('fu-5', D.c5, D.e1, 7, 'Send wrap-up report and invoice reminder', 'open', 2),
    _follow('fu-6', D.c1, D.e1, -10, 'Collect brand assets for festive campaign', 'done', 18),
    _follow('fu-7', D.c2, D.e2, -6, 'Confirm launch date with marketing head', 'done', 14),
  ]);

  _db.seed('client_feedback', [
    _feedback('fb-1', D.c4, 'vid-9', 'The intro is too slow and the logo colours look off. Please fix both.', true, 16),
    _feedback('fb-2', D.c4, 'vid-9', 'Music is too loud over the voice-over. Trim the outro as well.', true, 4),
    _feedback('fb-3', D.c1, 'vid-7', 'Loved the first cut of the festive highlights, great energy.', false, 3),
    _feedback('fb-4', D.c5, 'vid-11', 'Delivery received, thank you. We will post it this week.', false, 5),
    _feedback('fb-5', D.c3, null, 'Please include more product close-ups in upcoming shoots.', false, 9),
  ]);

  _db.seed('meta_campaigns', [
    _campaign('mc-1', D.c1, D.e7, 'Festive Lead Gen', 'act_100200', -25, 20, 120000, 'active', 420000, 910000, 48000, 320, 'Lookalike audiences performing well', 25),
    _campaign('mc-2', D.c2, D.e7, 'Product Launch Awareness', 'act_100311', -14, 30, 85000, 'active', 265000, 640000, 31000, 180, null, 14),
    _campaign('mc-3', D.c3, D.e7, 'Retargeting Q4', 'act_100422', -45, -2, 40000, 'paused', 98000, 210000, 9000, 55, 'Paused until new creatives arrive', 45),
    _campaign('mc-4', D.c5, D.e7, 'Winter Menu Promo', 'act_100533', -60, -10, 60000, 'completed', 310000, 700000, 42000, 410, 'Best ROAS this quarter', 60),
    _campaign('mc-5', D.c4, D.e7, 'Brand Story Teaser', null, 5, 35, 30000, 'planned', 0, 0, 0, 0, null, 3),
  ]);

  final now = DateTime.now();
  String md(int d) => _ymd(DateTime(now.year, now.month, d));
  _db.seed('meta_posts', [
    _post('mp-1', D.c1, 'mc-1', D.e7, 'both', 'Festive offers announcement', 'Big festive savings are here! Swipe to see the deals.', md(3), 'published', 'https://instagram.com/p/demo1', 24),
    _post('mp-2', D.c2, 'mc-2', D.e7, 'instagram', 'Product teaser carousel', 'Something new is coming. Stay tuned.', md(5), 'published', 'https://instagram.com/p/demo2', 20),
    _post('mp-3', D.c5, 'mc-4', D.e7, 'facebook', 'Winter menu highlights', 'Warm up with our winter specials.', md(8), 'published', 'https://facebook.com/demo/posts/3', 16),
    _post('mp-4', D.c1, 'mc-1', D.e7, 'instagram', 'Festive behind the scenes', 'A peek behind the camera at our festive shoot.', md(12), 'scheduled', null, 12),
    _post('mp-5', D.c3, 'mc-3', D.e7, 'facebook', 'Customer story spotlight', 'Meet Ayesha and hear her story.', md(15), 'scheduled', null, 10),
    _post('mp-6', D.c2, 'mc-2', D.e7, 'both', 'Launch countdown - 3 days', 'Three days to go!', md(18), 'planned', null, 8),
    _post('mp-7', D.c4, 'mc-5', D.e7, 'instagram', 'Brand story trailer', 'Our story, told on film.', md(21), 'planned', null, 6),
    _post('mp-8', D.c1, null, D.e7, 'instagram', 'Year-end thank you', 'Thank you for an amazing year.', md(24), 'planned', null, 4),
    _post('mp-9', D.c5, null, D.e7, 'both', 'New year menu preview', 'Preview of our new year dinner menu.', md(27), 'planned', null, 2),
  ]);
}

Row _proj(String id, String client, String name, int s, int e, int planned, String status, int age) => {
      'id': id,
      'client_id': client,
      'name': name,
      'period_start': _off(s),
      'period_end': _off(e),
      'videos_planned': planned,
      'status': status,
      'created_at': _ago(age),
      'updated_at': _ago(1),
    };

Row _shoot(String id, String client, String proj, String cam, int day, String loc, String desc, int planned, int actual, String status, String? notes, int age) => {
      'id': id,
      'client_id': client,
      'project_id': proj,
      'cameraman_id': cam,
      'shoot_date': _off(day),
      'location': loc,
      'description': desc,
      'planned_videos': planned,
      'actual_videos': actual,
      'status': status,
      'notes': notes,
      'created_at': _ago(age),
      'updated_at': _ago(1),
    };

Row _upload(String id, String shoot, String video, String file, String link, int age) => {
      'id': id,
      'shoot_id': shoot,
      'video_id': video,
      'file_name': file,
      'storage_link': link,
      'uploaded_at': _ago(age),
      'created_at': _ago(age),
      'updated_at': _ago(age),
    };

Row _follow(String id, String client, String emp, int due, String note, String status, int age) => {
      'id': id,
      'client_id': client,
      'assigned_to': emp,
      'due_date': _off(due),
      'note': note,
      'status': status,
      'completed_at': status == 'done' ? _ago(age - 3) : null,
      'created_by': D.e1,
      'created_at': _ago(age),
      'updated_at': _ago(1),
    };

Row _feedback(String id, String client, String? video, String text, bool revision, int age) => {
      'id': id,
      'client_id': client,
      'video_id': video,
      'feedback': text,
      'is_revision': revision,
      'created_by': D.e1,
      'created_at': _ago(age),
      'updated_at': _ago(age),
    };

Row _campaign(String id, String client, String emp, String name, String? ref, int s, int e, num budget, String status, int reach, int imp, int eng, int leads, String? notes, int age) => {
      'id': id,
      'client_id': client,
      'assigned_employee_id': emp,
      'meta_business_ref': ref,
      'name': name,
      'start_date': _off(s),
      'end_date': _off(e),
      'ad_budget': budget,
      'status': status,
      'reach': reach,
      'impressions': imp,
      'engagement': eng,
      'leads': leads,
      'notes': notes,
      'created_at': _ago(age),
      'updated_at': _ago(1),
    };

Row _post(String id, String client, String? campaign, String emp, String platform, String title, String caption, String day, String status, String? url, int age) => {
      'id': id,
      'client_id': client,
      'campaign_id': campaign,
      'assigned_employee_id': emp,
      'platform': platform,
      'title': title,
      'caption': caption,
      'planned_date': day,
      'status': status,
      'post_url': url,
      'published_at': status == 'published' ? _ago(age - 1) : null,
      'created_at': _ago(age),
      'updated_at': _ago(1),
    };
