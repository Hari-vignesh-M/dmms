import 'dart:math';
import '../demo_db.dart';
import '../demo_ids.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Demo handlers for: attendance, leave/permission, equipment, accounts, payroll,
// reports. Ports the pure rules of backend/src/lib/{attendance,equipment,finance}.js.
// Tables (Postgres names): attendance, overtime_records, leave_requests,
// permission_requests, equipment, equipment_assignments, equipment_maintenance,
// invoices, client_payments, financial_transactions, company_bank_accounts,
// employee_salary, salary_deductions, salary_payments.
// ─────────────────────────────────────────────────────────────────────────────

DemoDb get _d => DemoDb.I;

// ── company settings (the defaults of the real app) ──
const _offset = 330; // IST
const _standard = 490; // 8h 10m
const _startMin = 540; // 09:00
const num _rate = 30; // overtime ₹/hour
const num _permAllowance = 3; // permission hours / month
const num _permPerRequest = 1;
const _workingDays = 30;

const _categories = ['camera', 'lens', 'tripod', 'microphone', 'light', 'battery', 'memory_card', 'gimbal', 'accessory'];
const _manualStatuses = ['available', 'under_maintenance', 'damaged', 'lost'];
const _conditions = ['new', 'good', 'fair', 'poor'];
const _methods = ['cash', 'bank_transfer', 'upi', 'gpay', 'other'];

// ── generic helpers ──
num _n(num x) {
  final v = (x * 100).round() / 100;
  return v == v.roundToDouble() ? v.toInt() : v;
}

double _r2(num x) => (x * 100).round() / 100;
double? _numOf(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

String? _s(Object? v) {
  if (v == null) return null;
  final t = '$v'.trim();
  return t.isEmpty ? null : t;
}

final _dateRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _monthRe = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');
bool _isDate(String? s) => s != null && _dateRe.hasMatch(s) && DateTime.tryParse(s) != null;
bool _isMonth(String? s) => s != null && _monthRe.hasMatch(s);

String _two(int n) => n.toString().padLeft(2, '0');
String _ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';
DateTime _localNow() => DateTime.now().toUtc().add(const Duration(minutes: _offset));
String _today() => _ymd(_localNow());
String _month() => _today().substring(0, 7);
String _addDays(String day, int n) => _ymd(DateTime.parse('${day}T00:00:00Z').add(Duration(days: n)));

String _shiftMonth(String m, int by) => _ymd(DateTime.utc(int.parse(m.substring(0, 4)), int.parse(m.substring(5, 7)) + by, 1)).substring(0, 7);
String _monthEnd(String m) => _ymd(DateTime.utc(int.parse(m.substring(0, 4)), int.parse(m.substring(5, 7)) + 1, 0));

/// UTC ISO instant for a local wall-clock minute-of-day on [day].
String _atMinutes(String day, int mins) => DateTime.parse('${day}T00:00:00Z').add(Duration(minutes: mins - _offset)).toIso8601String();

int _localMin(DateTime t) => (t.toUtc().millisecondsSinceEpoch ~/ 60000 + _offset) % 1440;
String _localDate(DateTime t) => _ymd(t.toUtc().add(const Duration(minutes: _offset)));

Row _list(DemoReq r, List<Row> rows, {List<String> searchIn = const ['id'], List<String> filters = const []}) {
  final out = _d.paged(r, rows, searchIn: searchIn, filters: filters);
  return {...out, 'page': r.page, 'pageSize': r.pageSize};
}

Row _empBrief(Object? id, {bool manager = false}) {
  final e = _d.byId('employees', id);
  final dep = e?['department'];
  return {
    'id': id,
    'full_name': e?['full_name'] ?? 'Unknown',
    'employee_code': e?['employee_code'],
    'department_id': e?['department_id'] ?? (dep is Map ? dep['id'] : null),
    if (manager) 'reporting_manager_id': e?['reporting_manager_id'],
  };
}

String _empName(Object? id) => '${_d.byId('employees', id)?['full_name'] ?? 'Unknown'}';

String _clientName(Object? id) {
  final c = _d.byId('clients', id);
  return '${c?['business_name'] ?? c?['display_name'] ?? c?['name'] ?? '—'}';
}

Row _clientBrief(Object? id) {
  final c = _d.byId('clients', id);
  return {'id': id, 'business_name': _clientName(id), 'client_code': c?['client_code']};
}

bool _activeEmp(Row e, {bool excludeInactive = false}) {
  final st = e['employment_status'];
  return !(st == 'resigned' || st == 'terminated' || (excludeInactive && st == 'inactive'));
}

List<Row> _sortedBy(Iterable<Row> rows, String key, {bool desc = false}) {
  final l = rows.toList();
  l.sort((a, b) {
    final c = '${a[key] ?? ''}'.compareTo('${b[key] ?? ''}');
    return desc ? -c : c;
  });
  return l;
}

// ═════════════════════════════ ATTENDANCE ═════════════════════════════

Row _computeDay(String? ci, String? co) {
  var worked = 0, late = 0, early = 0, ot = 0;
  if (ci != null) {
    final a = DateTime.parse(ci);
    late = max(0, _localMin(a) - _startMin);
    if (co != null) {
      final b = DateTime.parse(co);
      worked = max(0, b.difference(a).inMinutes);
      final end = _startMin + _standard;
      final outLocal = _localMin(b);
      if (_localDate(a) == _localDate(b) && worked < _standard && outLocal < end) early = end - outLocal;
      if (worked > _standard) ot = worked - _standard;
    }
  }
  return {'worked_minutes': worked, 'late_minutes': late, 'early_leave_minutes': early, 'overtime_minutes': ot};
}

num _otAmount(num minutes) => _n(_r2(minutes / 60 * _rate));

/// Recompute derived figures and the overtime record for one attendance row.
void _recompute(Row a) {
  final calc = _computeDay(a['check_in'] as String?, a['check_out'] as String?);
  a.addAll(calc);
  a['updated_at'] = _d.now();
  final ot = _d.table('overtime_records');
  ot.removeWhere((x) => x['employee_id'] == a['employee_id'] && x['work_date'] == a['work_date']);
  final mins = calc['overtime_minutes'] as int;
  if (mins > 0) {
    ot.insert(0, {'id': _d.newId(), 'employee_id': a['employee_id'], 'work_date': a['work_date'], 'overtime_minutes': mins, 'rate_per_hour': _rate, 'amount': _otAmount(mins)});
  }
}

Row _attOut(Row a) => {...a, 'employee': _empBrief(a['employee_id'])};

Row? _attFor(Object? emp, String day) {
  for (final a in _d.table('attendance')) {
    if (a['employee_id'] == emp && a['work_date'] == day) return a;
  }
  return null;
}

Row _attBlank(String emp, String day, {String? ci, String? co, String status = 'present'}) => {
      'id': _d.newId(),
      'employee_id': emp,
      'work_date': day,
      'check_in': ci,
      'check_out': co,
      'status': status,
      'worked_minutes': 0,
      'late_minutes': 0,
      'early_leave_minutes': 0,
      'overtime_minutes': 0,
      'created_at': _d.now(),
      'updated_at': _d.now(),
    };

dynamic _attToday(DemoReq r) {
  final day = _today();
  return {'work_date': day, 'record': _attFor(D.e1, day), 'standard_minutes': _standard, 'utc_offset_minutes': _offset, 'overtime_rate_per_hour': _rate};
}

/// Same rules as the API: a punch must carry a valid position. Returns `{<prefix>_lat, _lng, _accuracy_m}`.
Row _punchLocation(DemoReq r, String prefix) {
  final b = r.json;
  final lat = b['lat'], lng = b['lng'], acc = b['accuracy_m'];
  if (lat is! num || lat < -90 || lat > 90) throw DemoError('lat: Latitude is required (-90 to 90)');
  if (lng is! num || lng < -180 || lng > 180) throw DemoError('lng: Longitude is required (-180 to 180)');
  return {'${prefix}_lat': lat, '${prefix}_lng': lng, '${prefix}_accuracy_m': acc is num ? acc : null};
}

dynamic _checkIn(DemoReq r) {
  final where = _punchLocation(r, 'check_in');
  final day = _today();
  final now = DateTime.now().toUtc().toIso8601String();
  final existing = _attFor(D.e1, day);
  if (existing?['check_in'] != null) throw DemoError('You have already checked in today', 409);
  if (existing?['status'] == 'leave') throw DemoError('You are on approved leave today', 409);
  final Row row;
  if (existing != null) {
    existing['check_in'] = now;
    existing['status'] = 'present';
    row = existing;
  } else {
    row = _attBlank(D.e1, day, ci: now);
    _d.table('attendance').insert(0, row);
  }
  row.addAll(where);
  _recompute(row);
  return _attOut(row);
}

dynamic _checkOut(DemoReq r) {
  final where = _punchLocation(r, 'check_out');
  final open = _sortedBy(_d.table('attendance').where((a) => a['employee_id'] == D.e1 && a['check_in'] != null && a['check_out'] == null), 'check_in', desc: true);
  if (open.isEmpty) throw DemoError('You have not checked in', 409);
  final row = open.first;
  final nowT = DateTime.now().toUtc();
  if (nowT.difference(DateTime.parse(row['check_in'] as String)).inMinutes > 20 * 60) {
    throw DemoError('This check-in is more than 20 hours old. Ask a manager to correct it.', 409);
  }
  row['check_out'] = nowT.toIso8601String();
  row.addAll(where);
  _recompute(row);
  return _attOut(row);
}

dynamic _attList(DemoReq r) {
  final month = _isMonth(r.query['month']) ? r.query['month']! : _month();
  final from = '$month-01', to = _monthEnd(month);
  final emp = r.query['employee_id'];
  final date = r.query['date'];
  final rows = _d.table('attendance').where((a) {
    if (emp != null && emp.isNotEmpty && a['employee_id'] != emp) return false;
    final wd = a['work_date'] as String;
    if (_isDate(date)) return wd == date;
    return wd.compareTo(from) >= 0 && wd.compareTo(to) <= 0;
  });
  final sorted = _sortedBy(rows, 'work_date', desc: true);
  return _list(r, sorted.map(_attOut).toList(), searchIn: const ['employee.full_name']);
}

String? _isoUtc(Object? v) {
  final s = _s(v);
  if (s == null) return null;
  final t = DateTime.tryParse(s);
  if (t == null) throw DemoError('Invalid date/time');
  return t.toUtc().toIso8601String();
}

dynamic _attManual(DemoReq r) {
  final b = r.json;
  final empId = _s(b['employee_id']);
  final day = _s(b['work_date']);
  if (empId == null) throw DemoError('Employee is required');
  if (!_isDate(day)) throw DemoError('Date must look like 2026-06-10');
  if (_d.byId('employees', empId) == null) throw DemoError('Employee not found', 404);
  final ci = _isoUtc(b['check_in']);
  final co = _isoUtc(b['check_out']);
  if (ci != null && co != null && !DateTime.parse(co).isAfter(DateTime.parse(ci))) throw DemoError('Check-out must be after check-in');
  final status = _s(b['status']);
  if (status != null && !const ['present', 'absent', 'leave', 'half_day', 'holiday'].contains(status)) throw DemoError('Invalid status');
  var row = _attFor(empId, day!);
  if (row == null) {
    row = _attBlank(empId, day, ci: ci, co: co, status: status ?? (ci != null ? 'present' : 'absent'));
    _d.table('attendance').insert(0, row);
  } else {
    if (b.containsKey('check_in')) row['check_in'] = ci;
    if (b.containsKey('check_out')) row['check_out'] = co;
    row['status'] = status ?? (row['check_in'] != null ? 'present' : 'absent');
  }
  _recompute(row);
  return _attOut(row);
}

Row _summariseMonth(List<Row> rows, {int leaveDays = 0, num permissionHours = 0}) {
  int sum(String k) => rows.fold<int>(0, (a, x) => a + ((x[k] as num?)?.toInt() ?? 0));
  final ot = sum('overtime_minutes');
  return {
    'days_present': rows.where((x) => x['check_in'] != null).length,
    'leave_days': leaveDays,
    'late_days': rows.where((x) => ((x['late_minutes'] as num?) ?? 0) > 0).length,
    'early_leave_days': rows.where((x) => ((x['early_leave_minutes'] as num?) ?? 0) > 0).length,
    'worked_minutes': sum('worked_minutes'),
    'late_minutes': sum('late_minutes'),
    'overtime_minutes': ot,
    'overtime_amount': _otAmount(ot),
    'permission_hours': permissionHours,
  };
}

List<Row> _attendanceItems(String month, {String? onlyEmp}) {
  final from = '$month-01', to = _monthEnd(month);
  final emps = _sortedBy(_d.table('employees').where((e) => _activeEmp(e) && (onlyEmp == null || e['id'] == onlyEmp)), 'full_name');
  return [
    for (final e in emps)
      () {
        final id = e['id'];
        final rows = _d.table('attendance').where((a) => a['employee_id'] == id && (a['work_date'] as String).compareTo(from) >= 0 && (a['work_date'] as String).compareTo(to) <= 0).toList();
        final leaves = _d.table('leave_requests').where((l) => l['employee_id'] == id && l['status'] == 'approved' && (l['leave_date'] as String).compareTo(from) >= 0 && (l['leave_date'] as String).compareTo(to) <= 0).length;
        final perm = _d.table('permission_requests').where((p) => p['employee_id'] == id && p['status'] == 'approved' && (p['request_date'] as String).compareTo(from) >= 0 && (p['request_date'] as String).compareTo(to) <= 0).fold<num>(0, (s, p) => s + (p['hours'] as num));
        final dep = e['department'];
        return <String, dynamic>{
          'employee_id': id,
          'name': e['full_name'],
          'code': e['employee_code'],
          'department': dep is Map ? dep['name'] : null,
          ..._summariseMonth(rows, leaveDays: leaves, permissionHours: perm),
        };
      }(),
  ];
}

dynamic _attReport(DemoReq r) {
  final month = _isMonth(r.query['month']) ? r.query['month']! : _month();
  final emp = r.query['employee_id'];
  final items = _attendanceItems(month, onlyEmp: (emp == null || emp.isEmpty) ? null : emp);
  return {'month': month, 'rate_per_hour': _rate, 'items': items};
}

// ═════════════════════════════ LEAVE & PERMISSION ═════════════════════════════

Row _reqOut(Row x) => {...x, 'employee': _empBrief(x['employee_id'], manager: true)};

void _assertWindow(String day) {
  final today = _today();
  if (day.compareTo(_addDays(today, -7)) < 0) throw DemoError('Requests can only be made for the last 7 days or later');
  if (day.compareTo(_addDays(today, 180)) > 0) throw DemoError('That date is too far ahead');
}

dynamic _reqList(DemoReq r, String table, String dateCol) {
  final month = r.query['month'];
  var rows = _d.table(table).where((x) {
    if (_isMonth(month)) {
      final dt = x[dateCol] as String;
      if (dt.compareTo('$month-01') < 0 || dt.compareTo(_monthEnd(month!)) > 0) return false;
    }
    return true;
  });
  rows = _sortedBy(rows, dateCol, desc: true);
  return _list(r, rows.map(_reqOut).toList(), searchIn: const ['reason', 'employee.full_name'], filters: const ['status', 'employee_id']);
}

num _usedHours(Object? emp, String month, {Object? excludeId}) {
  final from = '$month-01', to = _monthEnd(month);
  return _d.table('permission_requests').where((p) => p['employee_id'] == emp && p['status'] == 'approved' && p['id'] != excludeId && (p['request_date'] as String).compareTo(from) >= 0 && (p['request_date'] as String).compareTo(to) <= 0).fold<num>(0, (s, p) => s + (p['hours'] as num));
}

dynamic _leaveCreate(DemoReq r) {
  final b = r.json;
  final day = _s(b['leave_date']);
  final reason = _s(b['reason']);
  if (!_isDate(day)) throw DemoError('Leave date must look like 2026-06-10');
  if (reason == null || reason.length < 3) throw DemoError('Please give a reason');
  _assertWindow(day!);
  final dup = _d.table('leave_requests').any((x) => x['employee_id'] == D.e1 && x['leave_date'] == day && (x['status'] == 'pending' || x['status'] == 'approved'));
  if (dup) throw DemoError('You already have a leave request for that day', 409);
  final row = _d.insert('leave_requests', {'employee_id': D.e1, 'leave_type': 'casual', 'leave_date': day, 'reason': reason, 'status': 'pending', 'decided_by': null, 'decided_at': null, 'decision_note': null});
  return _reqOut(row);
}

dynamic _permCreate(DemoReq r) {
  final b = r.json;
  final day = _s(b['request_date']);
  final reason = _s(b['reason']);
  final hours = _numOf(b['hours']);
  if (!_isDate(day)) throw DemoError('Date must look like 2026-06-10');
  if (hours == null || hours < 0.5 || hours > 8) throw DemoError('Hours must be between 0.5 and 8');
  if (reason == null || reason.length < 3) throw DemoError('Please give a reason');
  if (hours > _permPerRequest) throw DemoError('A permission request can be at most $_permPerRequest hour(s)');
  _assertWindow(day!);
  final row = _d.insert('permission_requests', {'employee_id': D.e1, 'request_date': day, 'hours': _n(hours), 'reason': reason, 'status': 'pending', 'decided_by': null, 'decided_at': null, 'decision_note': null, 'deduction_applied': false});
  return _reqOut(row);
}

Row _loadForDecision(DemoReq r, String table) {
  final row = _d.byId(table, r.g(1));
  if (row == null) throw DemoError('Request not found', 404);
  if (row['status'] != 'pending') throw DemoError('This request is already ${row['status']}', 409);
  if (row['employee_id'] == D.e1) throw DemoError('You cannot approve your own request', 403);
  return row;
}

String _decision(DemoReq r) {
  final d = r.json['decision'];
  if (d != 'approve' && d != 'reject') throw DemoError('Decision must be approve or reject');
  return d as String;
}

dynamic _leaveDecide(DemoReq r) {
  final row = _loadForDecision(r, 'leave_requests');
  final approve = _decision(r) == 'approve';
  _d.update('leave_requests', row['id'], {'status': approve ? 'approved' : 'rejected', 'decided_by': 'user-1', 'decided_at': _d.now(), 'decision_note': _s(r.json['note'])});
  if (approve) _markLeave(row['employee_id'] as String, row['leave_date'] as String);
  return _reqOut(row);
}

/// Approved leave shows as a "leave" day in attendance (never overwrites a day that was worked).
void _markLeave(String emp, String day) {
  final ex = _attFor(emp, day);
  if (ex == null) {
    _d.table('attendance').insert(0, _attBlank(emp, day, status: 'leave'));
  } else if (ex['check_in'] == null) {
    ex['status'] = 'leave';
  }
}

dynamic _permDecide(DemoReq r) {
  final row = _loadForDecision(r, 'permission_requests');
  final approve = _decision(r) == 'approve';
  final note = _s(r.json['note']);
  var applied = false;
  Row? deduction;
  if (approve) {
    final month = (row['request_date'] as String).substring(0, 7);
    final hours = row['hours'] as num;
    final after = _usedHours(row['employee_id'], month) + hours;
    if (after > _permAllowance) {
      final sal = _salaryLatest(row['employee_id'] as String);
      final amount = _r2((_numOf(sal?['basic_salary']) ?? 0) / _workingDays / 2); // half-day rule
      applied = true;
      deduction = _d.insert('salary_deductions', {
        'employee_id': row['employee_id'],
        'month': '$month-01',
        'kind': 'permission',
        'amount': _n(amount),
        'reason': 'Monthly permission allowance of ${_permAllowance}h exceeded (${_n(after)}h after ${row['request_date']})${note == null ? '' : '. $note'}',
        'approved_by': D.e1,
      });
    }
  }
  _d.update('permission_requests', row['id'], {'status': approve ? 'approved' : 'rejected', 'decided_by': 'user-1', 'decided_at': _d.now(), 'decision_note': note, 'deduction_applied': applied});
  return {..._reqOut(row), if (deduction != null) 'deduction_amount': deduction['amount']};
}

dynamic _reqCancel(DemoReq r, String table) {
  final row = _d.byId(table, r.g(1));
  if (row == null || row['employee_id'] != D.e1) throw DemoError('Request not found', 404);
  if (row['status'] != 'pending') throw DemoError('Only pending requests can be cancelled', 409);
  _d.update(table, row['id'], {'status': 'cancelled'});
  return {...row};
}

dynamic _permUsage(DemoReq r) {
  final month = _isMonth(r.query['month']) ? r.query['month']! : _month();
  final emp = (r.query['employee_id'] ?? '').isNotEmpty ? r.query['employee_id'] : D.e1;
  final used = _usedHours(emp, month);
  return {'month': month, 'used_hours': used, 'allowance_hours': _permAllowance, 'remaining_hours': max(0, _permAllowance - used), 'max_hours_per_request': _permPerRequest};
}

// ═════════════════════════════ EQUIPMENT ═════════════════════════════

List<Row> _assignsOf(Object? eqId) => _d.table('equipment_assignments').where((a) => a['equipment_id'] == eqId).toList();

Row _assignOut(Row a) => {
      'id': a['id'],
      'team': a['team'],
      'issue_date': a['issue_date'],
      'expected_return_date': a['expected_return_date'],
      'actual_return_date': a['actual_return_date'],
      'damage_details': a['damage_details'],
      'employee': a['employee_id'] == null ? null : {'id': a['employee_id'], 'full_name': _empName(a['employee_id'])},
    };

Row? _openAssign(Object? eqId) {
  for (final a in _assignsOf(eqId)) {
    if (a['actual_return_date'] == null) return a;
  }
  return null;
}

bool _isOverdue(Row? a, String today) => a != null && a['actual_return_date'] == null && a['expected_return_date'] != null && (a['expected_return_date'] as String).compareTo(today) < 0;

Row _eqOut(Row e) {
  final open = _openAssign(e['id']);
  return {
    ...e,
    'assignments': _assignsOf(e['id']).map(_assignOut).toList(),
    'current': open == null ? null : _assignOut(open),
    'overdue': _isOverdue(open, _today()),
  };
}

dynamic _eqList(DemoReq r) => _list(r, _d.table('equipment').map(_eqOut).toList(), searchIn: const ['name', 'equipment_code', 'brand', 'serial_number'], filters: const ['category', 'status']);

dynamic _eqSummary(DemoReq r) {
  final items = _d.table('equipment');
  final byStatus = <String, int>{}, byCat = <String, int>{};
  var overdue = 0;
  double value = 0;
  final today = _today();
  for (final e in items) {
    byStatus['${e['status']}'] = (byStatus['${e['status']}'] ?? 0) + 1;
    byCat['${e['category']}'] = (byCat['${e['category']}'] ?? 0) + 1;
    value += _numOf(e['purchase_price']) ?? 0;
    if (_isOverdue(_openAssign(e['id']), today)) overdue++;
  }
  final maint = _d.table('equipment_maintenance').fold<double>(0, (s, m) => s + (_numOf(m['cost']) ?? 0));
  return {
    'total': items.length,
    'available': byStatus['available'] ?? 0,
    'assigned': (byStatus['assigned'] ?? 0) + (byStatus['in_use'] ?? 0),
    'under_maintenance': byStatus['under_maintenance'] ?? 0,
    'damaged': byStatus['damaged'] ?? 0,
    'lost': byStatus['lost'] ?? 0,
    'overdue_returns': overdue,
    'total_value': _n(value),
    'by_status': [for (final k in byStatus.keys) {'name': k, 'value': byStatus[k]}],
    'by_category': [for (final k in byCat.keys) {'name': k, 'value': byCat[k]}],
    'maintenance_cost': _n(maint),
  };
}

dynamic _eqMine(DemoReq r) {
  final rows = _d.table('equipment_assignments').where((a) => a['employee_id'] == D.e1 && a['actual_return_date'] == null);
  return [
    for (final a in _sortedBy(rows, 'issue_date', desc: true))
      () {
        final e = _d.byId('equipment', a['equipment_id']);
        return <String, dynamic>{
          ..._assignOut(a),
          'equipment': {'id': e?['id'], 'equipment_code': e?['equipment_code'], 'name': e?['name'], 'category': e?['category'], 'brand': e?['brand'], 'model': e?['model']},
        };
      }(),
  ];
}

Row _eqGet(Object? id) {
  final e = _d.byId('equipment', id);
  if (e == null) throw DemoError('Equipment not found', 404);
  return e;
}

dynamic _eqDetail(DemoReq r) {
  final e = _eqGet(r.g(1));
  final out = _eqOut(e);
  final hist = (out['assignments'] as List).cast<Row>();
  hist.sort((a, b) => '${b['issue_date']}'.compareTo('${a['issue_date']}'));
  final maint = _sortedBy(_d.table('equipment_maintenance').where((m) => m['equipment_id'] == e['id']), 'maintenance_date', desc: true);
  return {...out, 'assignments': hist, 'maintenance': maint};
}

Row _eqFields(Row b, {required bool create}) {
  final out = <String, dynamic>{};
  if (create || b.containsKey('name')) {
    final n = _s(b['name']);
    if (n == null || n.length < 2) throw DemoError('Name must be at least 2 characters');
    out['name'] = n;
  }
  if (create || b.containsKey('category')) {
    if (!_categories.contains(b['category'])) throw DemoError('Invalid category');
    out['category'] = b['category'];
  }
  for (final k in const ['brand', 'model', 'serial_number', 'remarks']) {
    if (b.containsKey(k)) out[k] = _s(b[k]);
  }
  if (b.containsKey('purchase_date')) {
    final v = _s(b['purchase_date']);
    if (v != null && !_isDate(v)) throw DemoError('Purchase date must look like 2026-06-10');
    out['purchase_date'] = v;
  }
  if (b.containsKey('purchase_price')) {
    final v = b['purchase_price'];
    final p = v == null ? null : _numOf(v);
    if (v != null && (p == null || p < 0)) throw DemoError('Purchase price must be zero or more');
    out['purchase_price'] = p == null ? null : _n(p);
  }
  if (b.containsKey('condition')) {
    if (!_conditions.contains(b['condition'])) throw DemoError('Invalid condition');
    out['condition'] = b['condition'];
  }
  if (b.containsKey('status')) {
    final st = b['status'];
    if (st != null && !_manualStatuses.contains(st)) throw DemoError('Invalid status');
    if (st != null) out['status'] = st;
  }
  return out;
}

dynamic _eqCreate(DemoReq r) {
  final b = r.json;
  final f = _eqFields(b, create: true);
  var code = _s(b['equipment_code'])?.toUpperCase();
  if (code != null && code.length < 2) throw DemoError('Equipment code is too short');
  if (code == null) {
    var n = _d.table('equipment').length + 1;
    code = 'EQ-${n.toString().padLeft(4, '0')}';
    while (_d.table('equipment').any((e) => e['equipment_code'] == code)) {
      n++;
      code = 'EQ-${n.toString().padLeft(4, '0')}';
    }
  } else if (_d.table('equipment').any((e) => e['equipment_code'] == code)) {
    throw DemoError('That equipment code already exists', 409);
  }
  return _d.insert('equipment', {'brand': null, 'model': null, 'serial_number': null, 'purchase_date': null, 'purchase_price': null, 'remarks': null, 'condition': 'good', 'status': 'available', ...f, 'equipment_code': code});
}

dynamic _eqUpdate(DemoReq r) {
  final before = _eqGet(r.g(1));
  final f = _eqFields(r.json, create: false);
  if (f.containsKey('status') && (before['status'] == 'assigned' || before['status'] == 'in_use')) {
    throw DemoError('This item is issued. Record its return before changing the status.', 409);
  }
  return _d.update('equipment', before['id'], f);
}

dynamic _eqDelete(DemoReq r) {
  final e = _eqGet(r.g(1));
  if (e['status'] == 'assigned' || e['status'] == 'in_use') throw DemoError('Return the item before deleting it', 409);
  _d.remove('equipment', e['id']);
  _d.table('equipment_assignments').removeWhere((a) => a['equipment_id'] == e['id']);
  _d.table('equipment_maintenance').removeWhere((m) => m['equipment_id'] == e['id']);
  return null;
}

dynamic _eqIssue(DemoReq r) {
  final item = _eqGet(r.g(1));
  final b = r.json;
  final emp = _s(b['employee_id']);
  final team = _s(b['team']);
  final issue = _s(b['issue_date']) ?? _today();
  final due = _s(b['expected_return_date']);
  if (emp == null && team == null) throw DemoError('Choose an employee or enter a team');
  if (emp != null && _d.byId('employees', emp) == null) throw DemoError('Employee not found', 404);
  if (!_isDate(issue) || (due != null && !_isDate(due))) throw DemoError('Dates must look like 2026-06-10');
  if (due != null && due.compareTo(issue) < 0) throw DemoError('Expected return must be on or after the issue date');
  if (item['status'] != 'available') throw DemoError('This item is ${'${item['status']}'.replaceAll('_', ' ')} and cannot be issued', 409);
  if (_openAssign(item['id']) != null) throw DemoError('This item already has an open assignment', 409);
  final row = _d.insert('equipment_assignments', {'equipment_id': item['id'], 'employee_id': emp, 'team': team, 'issue_date': issue, 'expected_return_date': due, 'actual_return_date': null, 'damage_details': null});
  _d.update('equipment', item['id'], {'status': 'assigned'});
  return _assignOut(row);
}

dynamic _eqReturn(DemoReq r) {
  final item = _eqGet(r.g(1));
  final b = r.json;
  final outcome = _s(b['outcome']) ?? 'available';
  if (!_manualStatuses.contains(outcome)) throw DemoError('Invalid outcome');
  final damage = _s(b['damage_details']);
  if (outcome == 'damaged' && (damage == null || damage.length < 3)) throw DemoError('Describe the damage');
  final cond = _s(b['condition']);
  if (cond != null && !_conditions.contains(cond)) throw DemoError('Invalid condition');
  final open = _openAssign(item['id']);
  if (open == null) throw DemoError('This item is not currently issued', 409);
  final date = _s(b['return_date']) ?? _today();
  if (!_isDate(date)) throw DemoError('Return date must look like 2026-06-10');
  if (date.compareTo(open['issue_date'] as String) < 0) throw DemoError('Return date is before the issue date');
  _d.update('equipment_assignments', open['id'], {'actual_return_date': date, 'damage_details': damage});
  return _d.update('equipment', item['id'], {'status': outcome, 'condition': outcome == 'damaged' ? 'poor' : (cond ?? item['condition'])});
}

dynamic _eqMaintenance(DemoReq r) {
  final item = _eqGet(r.g(1));
  final b = r.json;
  final desc = _s(b['description']);
  final cost = b['cost'] == null ? 0.0 : _numOf(b['cost']);
  final date = _s(b['maintenance_date']) ?? _today();
  if (desc == null || desc.length < 3) throw DemoError('Describe the maintenance (at least 3 characters)');
  if (cost == null || cost < 0) throw DemoError('Cost must be zero or more');
  if (!_isDate(date)) throw DemoError('Date must look like 2026-06-10');
  final hold = b['mark_under_maintenance'] == true;
  if (hold && (item['status'] == 'assigned' || item['status'] == 'in_use')) throw DemoError('Return the item before sending it for maintenance', 409);
  final row = _d.insert('equipment_maintenance', {'equipment_id': item['id'], 'maintenance_date': date, 'description': desc, 'cost': _n(cost)});
  if (hold) _d.update('equipment', item['id'], {'status': 'under_maintenance'});
  return row;
}

// ═════════════════════════════ ACCOUNTS ═════════════════════════════

List<Row> _paymentsOf(Object? invId) => _sortedBy(_d.table('client_payments').where((p) => p['invoice_id'] == invId), 'paid_on');

double _netPaid(List<Row> ps) => _r2(ps.fold<double>(0, (s, p) => s + (p['kind'] == 'refund' ? -1 : 1) * (_numOf(p['amount']) ?? 0)));
double _outstanding(num total, num paid) => max(0, _r2(total - paid)).toDouble();

String _invoiceStatus(num total, num paid, String? due, String today, {bool cancelled = false}) {
  if (cancelled) return 'cancelled';
  if (paid >= total) return 'paid';
  if (due != null && due.compareTo(today) < 0) return 'overdue';
  return paid > 0 ? 'partial' : 'pending';
}

String? _validatePayment(num total, num paid, num amount, String kind) {
  if (kind == 'refund') return amount <= paid ? null : 'Refund is more than the amount paid';
  return amount <= _outstanding(total, paid) + 0.0001 ? null : 'Payment is more than the balance (${_n(_outstanding(total, paid))})';
}

Row _invOut(Row inv) {
  final ps = _paymentsOf(inv['id']);
  final paid = _netPaid(ps);
  return {
    ...inv,
    'client': _clientBrief(inv['client_id']),
    'payments': [for (final p in ps) {'id': p['id'], 'amount': p['amount'], 'kind': p['kind'], 'method': p['method'], 'transaction_ref': p['transaction_ref'], 'paid_on': p['paid_on']}],
    'paid': _n(paid),
    'balance': _n(_outstanding(_numOf(inv['total_amount']) ?? 0, paid)),
  };
}

/// "Overdue" depends on today's date, so refresh before reading.
void _refreshOverdue() {
  final today = _today();
  for (final i in _d.table('invoices')) {
    final due = i['due_date'] as String?;
    if ((i['status'] == 'pending' || i['status'] == 'partial') && due != null && due.compareTo(today) < 0) i['status'] = 'overdue';
  }
}

/// Keep the client card (collected / pending) in step with invoices.
void _syncClient(Object? clientId) {
  final c = _d.byId('clients', clientId);
  if (c == null) return;
  double collected = 0, pending = 0;
  for (final i in _d.table('invoices').where((x) => x['client_id'] == clientId && x['status'] != 'cancelled')) {
    final paid = _netPaid(_paymentsOf(i['id']));
    collected += paid;
    pending += _outstanding(_numOf(i['total_amount']) ?? 0, paid);
  }
  c['collected_amount'] = _n(collected);
  c['pending_amount'] = _n(pending);
}

Row _invGet(Object? id) {
  final i = _d.byId('invoices', id);
  if (i == null) throw DemoError('Invoice not found', 404);
  return i;
}

dynamic _invList(DemoReq r) {
  _refreshOverdue();
  final rows = _sortedBy(_d.table('invoices'), 'invoice_date', desc: true);
  return _list(r, rows.map(_invOut).toList(), searchIn: const ['invoice_number'], filters: const ['status', 'client_id']);
}

String _nextInvoiceNumber(String date) {
  final prefix = 'INV-${date.substring(0, 7).replaceAll('-', '')}-';
  var n = _d.table('invoices').where((i) => '${i['invoice_number']}'.startsWith(prefix)).length + 1;
  while (_d.table('invoices').any((i) => i['invoice_number'] == '$prefix${n.toString().padLeft(4, '0')}')) {
    n++;
  }
  return '$prefix${n.toString().padLeft(4, '0')}';
}

dynamic _invCreate(DemoReq r) {
  final b = r.json;
  final cid = _s(b['client_id']);
  final total = _numOf(b['total_amount']);
  final pkg = b['package_amount'] == null ? 0.0 : _numOf(b['package_amount']);
  final date = _s(b['invoice_date']) ?? _today();
  final due = _s(b['due_date']);
  if (cid == null || _d.byId('clients', cid) == null) throw DemoError('Client not found', 404);
  if (total == null || total <= 0) throw DemoError('Total amount must be greater than zero');
  if (pkg == null || pkg < 0) throw DemoError('Package amount must be zero or more');
  if (!_isDate(date) || (due != null && !_isDate(due))) throw DemoError('Dates must look like 2026-06-10');
  if (due != null && due.compareTo(date) < 0) throw DemoError('Due date must be on or after the invoice date');
  final row = _d.insert('invoices', {
    'client_id': cid,
    'project_id': _s(b['project_id']),
    'package_amount': _n(pkg),
    'total_amount': _n(total),
    'invoice_date': date,
    'due_date': due,
    'status': _invoiceStatus(total, 0, due, _today()),
    'invoice_number': _nextInvoiceNumber(date),
  });
  _syncClient(cid);
  return _invOut(row);
}

dynamic _invUpdate(DemoReq r) {
  final inv = _invGet(r.g(1));
  final before = _invOut(inv);
  if (inv['status'] == 'cancelled') throw DemoError('A cancelled invoice cannot be edited', 409);
  final b = r.json;
  final total = b.containsKey('total_amount') ? _numOf(b['total_amount']) : _numOf(inv['total_amount']);
  if (total == null || total <= 0) throw DemoError('Total amount must be greater than zero');
  final paid = (before['paid'] as num);
  if (total < paid) throw DemoError('Total cannot be less than the $paid already received');
  final due = b.containsKey('due_date') ? _s(b['due_date']) : inv['due_date'] as String?;
  if (due != null && !_isDate(due)) throw DemoError('Due date must look like 2026-06-10');
  final patch = <String, dynamic>{'total_amount': _n(total), 'due_date': due, 'status': _invoiceStatus(total, paid, due, _today())};
  if (b.containsKey('package_amount')) {
    final p = _numOf(b['package_amount']);
    if (p == null || p < 0) throw DemoError('Package amount must be zero or more');
    patch['package_amount'] = _n(p);
  }
  _d.update('invoices', inv['id'], patch);
  _syncClient(inv['client_id']);
  return _invOut(inv);
}

dynamic _invCancel(DemoReq r) {
  final inv = _invGet(r.g(1));
  if ((_invOut(inv)['paid'] as num) > 0) throw DemoError('This invoice has payments. Refund them first, then cancel.', 409);
  _d.update('invoices', inv['id'], {'status': 'cancelled'});
  _syncClient(inv['client_id']);
  return _invOut(inv);
}

// ── funding sources: every money movement is tied to cash in hand or a bank ──

double _bankBalance(Row a) {
  final delta = _d.table('financial_transactions').where((t) => t['bank_account_id'] == a['id']).fold<double>(0, (s, t) => s + (t['direction'] == 'credit' ? 1 : -1) * (_numOf(t['amount']) ?? 0));
  return _r2((_numOf(a['opening_balance']) ?? 0) + delta);
}

double _cashBalance() {
  var b = 0.0;
  for (final e in _d.table('cash_entries')) {
    b += (e['kind'] == 'add' ? 1 : -1) * (_numOf(e['amount']) ?? 0);
  }
  for (final t in _d.table('financial_transactions')) {
    if (t['method'] == 'cash') b += (t['direction'] == 'credit' ? 1 : -1) * (_numOf(t['amount']) ?? 0);
  }
  return _r2(b);
}

/// Validates the funding source for a movement and returns the bank id to store (null for cash).
String? _funding(String method, Object? rawBankId, String direction, num amount) {
  if (method == 'cash') {
    if (direction == 'debit') {
      final bal = _cashBalance();
      if (amount > bal + 0.0001) throw DemoError('Not enough cash in hand (₹${bal.toStringAsFixed(2)})');
    }
    return null;
  }
  final id = _s(rawBankId);
  if (id == null) throw DemoError('Choose the bank account for this payment');
  final bank = _d.byId('company_bank_accounts', id);
  if (bank == null) throw DemoError('Bank account not found');
  if (bank['is_active'] != true) throw DemoError('That bank account is inactive');
  if (direction == 'debit') {
    final bal = _bankBalance(bank);
    if (amount > bal + 0.0001) throw DemoError('Not enough balance in ${bank['bank_name']} (₹${bal.toStringAsFixed(2)})');
  }
  return id;
}

dynamic _fundingSources(DemoReq r) {
  final accounts = _sortedBy(_d.table('company_bank_accounts').where((a) => a['is_active'] == true), 'created_at');
  return {
    'cash_balance': _n(_cashBalance()),
    'banks': [for (final a in accounts) {'id': a['id'], 'bank_name': a['bank_name'], 'account_last4': a['account_last4'], 'current_balance': _n(_bankBalance(a))}],
  };
}

dynamic _cashList(DemoReq r) {
  final items = <Row>[];
  for (final e in _d.table('cash_entries')) {
    final note = _s(e['source_note']);
    final add = e['kind'] == 'add';
    items.add({
      'id': 'ce-${e['id']}',
      'entry_date': e['entry_date'],
      'description': '${add ? 'Cash added' : 'Cash taken out'}${note == null ? '' : ': $note'}',
      'direction': add ? 'credit' : 'debit',
      'amount': e['amount'],
      'source': 'owner',
      '_c': '${e['created_at']}',
    });
  }
  for (final t in _d.table('financial_transactions').where((t) => t['method'] == 'cash')) {
    items.add({'id': t['id'], 'entry_date': t['txn_date'], 'description': t['description'], 'direction': t['direction'], 'amount': t['amount'], 'source': 'ledger', '_c': '${t['created_at']}'});
  }
  double tin = 0, tout = 0;
  for (final i in items) {
    final v = _numOf(i['amount']) ?? 0;
    if (i['direction'] == 'credit') {
      tin += v;
    } else {
      tout += v;
    }
  }
  // Cash starts at zero: balance_after is what was in the till after each line.
  final book = _withRunning(0, items);
  return {'balance': _n(_r2(tin - tout)), 'total_in': _n(_r2(tin)), 'total_out': _n(_r2(tout)), 'items': book.take(200).toList()};
}

/// Passbook: oldest first with the balance after each row, returned newest first.
List<Row> _withRunning(num opening, List<Row> rows) {
  final asc = [...rows]..sort((x, y) {
      final c = '${x['entry_date']}'.compareTo('${y['entry_date']}');
      return c != 0 ? c : '${x['_c']}'.compareTo('${y['_c']}');
    });
  var bal = opening.toDouble();
  final out = <Row>[];
  for (final r in asc) {
    bal = _r2(bal + (r['direction'] == 'credit' ? 1 : -1) * (_numOf(r['amount']) ?? 0));
    out.add(Row.from(r)..remove('_c')..['balance_after'] = _n(bal));
  }
  return out.reversed.toList();
}

dynamic _bankStatement(DemoReq r) {
  final acc = _d.byId('company_bank_accounts', r.g(1));
  if (acc == null) throw DemoError('Bank account not found', 404);
  final rows = <Row>[
    for (final t in _d.table('financial_transactions').where((t) => t['bank_account_id'] == acc['id']))
      {'id': t['id'], 'entry_date': t['txn_date'], 'description': t['description'], 'direction': t['direction'], 'amount': t['amount'], 'method': t['method'], 'transaction_ref': t['transaction_ref'], '_c': '${t['created_at']}'},
  ];
  double tin = 0, tout = 0;
  for (final x in rows) {
    final v = _numOf(x['amount']) ?? 0;
    if (x['direction'] == 'credit') {
      tin += v;
    } else {
      tout += v;
    }
  }
  final opening = _numOf(acc['opening_balance']) ?? 0;
  return {
    'account': {'id': acc['id'], 'bank_name': acc['bank_name'], 'account_holder': acc['account_holder'], 'account_last4': acc['account_last4'], 'is_active': acc['is_active']},
    'opening_balance': _n(_r2(opening)),
    'total_in': _n(_r2(tin)),
    'total_out': _n(_r2(tout)),
    'balance': _n(_r2(opening + tin - tout)),
    'items': _withRunning(opening, rows).take(500).toList(),
  };
}

dynamic _cashCreate(DemoReq r) {
  final b = r.json;
  final kind = b['kind'];
  final amount = _numOf(b['amount']);
  final note = _s(b['note']);
  final date = _s(b['entry_date']) ?? _today();
  if (kind != 'add' && kind != 'withdraw') throw DemoError('kind must be add or withdraw');
  if (amount == null || amount <= 0) throw DemoError('Amount must be greater than zero');
  if (note != null && note.length > 200) throw DemoError('Note must be 200 characters or fewer');
  if (!_isDate(date)) throw DemoError('Date must look like 2026-06-10');
  if (kind == 'withdraw') {
    final bal = _cashBalance();
    if (amount > bal + 0.0001) throw DemoError('Not enough cash in hand (₹${bal.toStringAsFixed(2)})');
  }
  return _d.insert('cash_entries', {'entry_date': date, 'kind': kind, 'amount': _n(amount), 'source_note': note});
}

dynamic _payCreate(DemoReq r) {
  final inv = _invGet(r.g(1));
  final out = _invOut(inv);
  if (inv['status'] == 'cancelled') throw DemoError('This invoice is cancelled', 409);
  final b = r.json;
  final amount = _numOf(b['amount']);
  final kind = _s(b['kind']) ?? 'payment';
  final method = _s(b['method']) ?? 'bank_transfer';
  final paidOn = _s(b['paid_on']) ?? _today();
  if (amount == null || amount <= 0) throw DemoError('Amount must be greater than zero');
  if (!const ['payment', 'advance', 'refund'].contains(kind)) throw DemoError('Invalid payment kind');
  if (!_methods.contains(method)) throw DemoError('Invalid payment method');
  if (!_isDate(paidOn)) throw DemoError('Date must look like 2026-06-10');
  final total = _numOf(inv['total_amount']) ?? 0;
  final paid = (out['paid'] as num);
  final problem = _validatePayment(total, paid, amount, kind);
  if (problem != null) throw DemoError(problem);
  final bankId = _funding(method, b['bank_account_id'], kind == 'refund' ? 'debit' : 'credit', amount);
  final row = _d.insert('client_payments', {'invoice_id': inv['id'], 'amount': _n(amount), 'kind': kind, 'method': method, 'transaction_ref': _s(b['transaction_ref']), 'paid_on': paidOn});
  final newPaid = _r2(paid + (kind == 'refund' ? -amount : amount));
  final status = _invoiceStatus(total, newPaid, inv['due_date'] as String?, _today());
  inv['status'] = status;
  _d.insert('financial_transactions', {
    'txn_date': paidOn,
    'description': '${kind == 'refund' ? 'Refund' : 'Payment'} · ${inv['invoice_number']} · ${_clientName(inv['client_id'])}',
    'party_type': 'client',
    'party_id': inv['client_id'],
    'direction': kind == 'refund' ? 'debit' : 'credit',
    'amount': _n(amount),
    'method': method,
    'transaction_ref': _s(b['transaction_ref']),
    'remarks': null,
    'bank_account_id': bankId,
    'created_by': 'user-1',
  });
  _syncClient(inv['client_id']);
  return {'payment': row, 'invoice_status': status, 'balance': _n(_outstanding(total, newPaid))};
}

dynamic _txnList(DemoReq r) {
  final month = r.query['month'];
  final dir = r.query['direction'];
  final rows = _d.table('financial_transactions').where((t) {
    if ((dir == 'credit' || dir == 'debit') && t['direction'] != dir) return false;
    if (_isMonth(month)) {
      final dt = t['txn_date'] as String;
      if (dt.compareTo('$month-01') < 0 || dt.compareTo(_monthEnd(month!)) > 0) return false;
    }
    return true;
  }).toList();
  rows.sort((a, b) {
    final c = '${b['txn_date']}'.compareTo('${a['txn_date']}');
    return c != 0 ? c : '${b['created_at']}'.compareTo('${a['created_at']}');
  });
  return _list(r, [for (final t in rows) _txnOut(t)], searchIn: const ['description']);
}

Row _txnOut(Row t) {
  final b = t['bank_account_id'] == null ? null : _d.byId('company_bank_accounts', t['bank_account_id']);
  return {...t, 'bank': b == null ? null : {'id': b['id'], 'bank_name': b['bank_name'], 'account_last4': b['account_last4']}};
}

dynamic _txnCreate(DemoReq r) {
  final b = r.json;
  final dir = b['direction'];
  final amount = _numOf(b['amount']);
  final desc = _s(b['description']);
  final date = _s(b['txn_date']) ?? _today();
  final method = _s(b['method']) ?? 'cash';
  final party = _s(b['party_type']);
  if (dir != 'credit' && dir != 'debit') throw DemoError('Direction must be credit or debit');
  if (amount == null || amount <= 0) throw DemoError('Amount must be greater than zero');
  if (desc == null || desc.length < 3) throw DemoError('Description must be at least 3 characters');
  if (!_isDate(date)) throw DemoError('Date must look like 2026-06-10');
  if (!_methods.contains(method)) throw DemoError('Invalid payment method');
  if (party != null && !const ['client', 'vendor', 'employee', 'other'].contains(party)) throw DemoError('Invalid party type');
  final bankId = _funding(method, b['bank_account_id'], dir as String, amount);
  return _d.insert('financial_transactions', {
    'txn_date': date,
    'description': desc,
    'party_type': party,
    'party_id': null,
    'direction': dir,
    'amount': _n(amount),
    'method': method,
    'transaction_ref': _s(b['transaction_ref']),
    'remarks': _s(b['remarks']),
    'bank_account_id': bankId,
    'created_by': 'user-1',
  });
}

dynamic _bankList(DemoReq r) {
  final accounts = _sortedBy(_d.table('company_bank_accounts'), 'created_at');
  return [
    for (final a in accounts)
      () {
        final delta = _d.table('financial_transactions').where((t) => t['bank_account_id'] == a['id']).fold<double>(0, (s, t) => s + (t['direction'] == 'credit' ? 1 : -1) * (_numOf(t['amount']) ?? 0));
        return <String, dynamic>{
          'id': a['id'],
          'bank_name': a['bank_name'],
          'account_holder': a['account_holder'],
          'account_last4': a['account_last4'],
          'ifsc_code': a['ifsc_code'],
          'branch': a['branch'],
          'account_type': a['account_type'],
          'opening_balance': a['opening_balance'],
          'is_active': a['is_active'],
          'account_number_masked': a['account_last4'] == null ? null : '•••• ${a['account_last4']}',
          'current_balance': _n(_r2((_numOf(a['opening_balance']) ?? 0) + delta)),
        };
      }(),
  ];
}

dynamic _bankCreate(DemoReq r) {
  final b = r.json;
  final name = _s(b['bank_name']);
  final holder = _s(b['account_holder']);
  final number = _s(b['account_number']);
  final ifsc = _s(b['ifsc_code'])?.toUpperCase();
  final type = _s(b['account_type']);
  final opening = b['opening_balance'] == null ? 0.0 : _numOf(b['opening_balance']);
  if (name == null || name.length < 2) throw DemoError('Bank name must be at least 2 characters');
  if (holder == null || holder.length < 2) throw DemoError('Account holder must be at least 2 characters');
  if (number == null || !RegExp(r'^\d{6,20}$').hasMatch(number)) throw DemoError('Account number must be 6–20 digits');
  if (ifsc != null && !RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$').hasMatch(ifsc)) throw DemoError('Invalid IFSC code');
  if (type != null && !const ['current', 'savings', 'cash_credit', 'other'].contains(type)) throw DemoError('Invalid account type');
  if (opening == null) throw DemoError('Opening balance must be a number');
  // The full number is never stored or returned: only the last four digits.
  final row = _d.insert('company_bank_accounts', {'bank_name': name, 'account_holder': holder, 'account_last4': number.substring(number.length - 4), 'ifsc_code': ifsc, 'branch': _s(b['branch']), 'account_type': type, 'opening_balance': _n(opening), 'is_active': true});
  return {'id': row['id'], 'bank_name': row['bank_name'], 'account_last4': row['account_last4']};
}

dynamic _bankActive(DemoReq r) {
  final a = _d.byId('company_bank_accounts', r.g(1));
  if (a == null) throw DemoError('Bank account not found', 404);
  final v = r.json['is_active'];
  if (v is! bool) throw DemoError('is_active must be true or false');
  a['is_active'] = v;
  return {'id': a['id'], 'is_active': v};
}

dynamic _accSummary(DemoReq r) {
  _refreshOverdue();
  final month = _isMonth(r.query['month']) ? r.query['month']! : _month();
  final from = '$month-01', to = _monthEnd(month);
  final rows = _d.table('financial_transactions').where((t) => (t['txn_date'] as String).compareTo('${_shiftMonth(month, -5)}-01') >= 0 && (t['txn_date'] as String).compareTo(to) <= 0).toList();
  double sum(Iterable<Row> l, String dir) => _r2(l.where((t) => t['direction'] == dir).fold<double>(0, (s, t) => s + (_numOf(t['amount']) ?? 0)));
  final inMonth = rows.where((t) => (t['txn_date'] as String).compareTo(from) >= 0 && (t['txn_date'] as String).compareTo(to) <= 0).toList();
  final open = <Row>[];
  for (final i in _d.table('invoices').where((x) => x['status'] != 'cancelled')) {
    final bal = _outstanding(_numOf(i['total_amount']) ?? 0, _netPaid(_paymentsOf(i['id'])));
    if (bal > 0) open.add({'status': i['status'], 'client_id': i['client_id'], 'balance': bal});
  }
  final byClient = <String, double>{};
  for (final i in open) {
    final n = _clientName(i['client_id']);
    byClient[n] = _r2((byClient[n] ?? 0) + (i['balance'] as double));
  }
  final overdue = open.where((i) => i['status'] == 'overdue');
  final top = byClient.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final trend = <Row>[];
  for (var k = -5; k <= 0; k++) {
    final m = _shiftMonth(month, k);
    final list = rows.where((t) => (t['txn_date'] as String).startsWith(m)).toList();
    trend.add({'month': m, 'income': _n(sum(list, 'credit')), 'expenses': _n(sum(list, 'debit'))});
  }
  final inc = sum(inMonth, 'credit'), exp = sum(inMonth, 'debit');
  return {
    'month': month,
    'income': _n(inc),
    'expenses': _n(exp),
    'net': _n(_r2(inc - exp)),
    'outstanding': _n(_r2(open.fold<double>(0, (s, i) => s + (i['balance'] as double)))),
    'overdue_count': overdue.length,
    'overdue_amount': _n(_r2(overdue.fold<double>(0, (s, i) => s + (i['balance'] as double)))),
    'top_pending_clients': [for (final e in top.take(5)) {'name': e.key, 'value': _n(e.value)}],
    'trend': trend,
    'cash_balance': _n(_cashBalance()),
    'bank_balance_total': _n(_r2(_d.table('company_bank_accounts').where((a) => a['is_active'] == true).fold<double>(0, (s, a) => s + _bankBalance(a)))),
  };
}

// ═════════════════════════════ PAYROLL ═════════════════════════════

Row? _salaryLatest(String emp, {String? on}) {
  final rows = _d.table('employee_salary').where((s) => s['employee_id'] == emp && (on == null || '${s['effective_from']}'.compareTo(on) <= 0));
  final sorted = _sortedBy(rows, 'effective_from', desc: true);
  return sorted.isEmpty ? null : sorted.first;
}

Row _payslip(num basic, num overtime, num deductions) {
  final gross = _r2(basic + overtime);
  final net = _r2(gross - deductions);
  return {'basic_salary': _n(basic), 'overtime_amount': _n(overtime), 'deductions_total': _n(deductions), 'net_payable': _n(max(0, net)), 'shortfall': net < 0 ? _n(-net) : 0};
}

Row? _paymentFor(Object? emp, String monthStart) {
  for (final p in _d.table('salary_payments')) {
    if (p['employee_id'] == emp && p['month'] == monthStart) return p;
  }
  return null;
}

/// Everything payroll needs for one month.
List<Row> _gather(String month, {String? onlyEmp}) {
  final start = '$month-01', end = _monthEnd(month);
  final emps = _sortedBy(
    _d.table('employees').where((e) {
      if (!_activeEmp(e, excludeInactive: true)) return false;
      if (onlyEmp != null && e['id'] != onlyEmp) return false;
      final doj = _s(e['date_of_joining']);
      return doj == null || doj.substring(0, min(10, doj.length)).compareTo(end) <= 0;
    }),
    'full_name',
  );
  return [
    for (final e in emps)
      () {
        final id = e['id'] as String;
        final sal = _salaryLatest(id, on: end);
        final ot = _d.table('overtime_records').where((o) => o['employee_id'] == id && (o['work_date'] as String).compareTo(start) >= 0 && (o['work_date'] as String).compareTo(end) <= 0).fold<double>(0, (s, o) => s + (_numOf(o['amount']) ?? 0));
        final ded = _d.table('salary_deductions').where((x) => x['employee_id'] == id && x['month'] == start).fold<double>(0, (s, x) => s + (_numOf(x['amount']) ?? 0));
        final dep = e['department'];
        return <String, dynamic>{
          'employee': {'id': id, 'full_name': e['full_name'], 'employee_code': e['employee_code'], 'department': dep is Map ? dep['name'] : null},
          'missing_salary': sal == null,
          ..._payslip(sal == null ? 0 : (_numOf(sal['basic_salary']) ?? 0), ot, ded),
          'payment': _paymentFor(id, start),
        };
      }(),
  ];
}

String _monthParam(DemoReq r) {
  final m = r.query['month'] ?? (r.body is Map ? (r.body as Map)['month'] : null);
  if (m is! String || !_isMonth(m)) throw DemoError('Month must look like 2026-06');
  return m;
}

dynamic _payPreview(DemoReq r) {
  final month = _monthParam(r);
  final rows = _gather(month);
  bool paid(Row x) => (x['payment'] as Row?)?['status'] == 'paid';
  num net(Row x) => paid(x) ? (x['payment'] as Row)['net_payable'] as num : x['net_payable'] as num;
  return {
    'month': month,
    'items': rows,
    'totals': {
      'employees': rows.length,
      'net_payable': _n(rows.fold<double>(0, (s, x) => s + net(x))),
      'overtime': _n(rows.fold<double>(0, (s, x) => s + (x['overtime_amount'] as num))),
      'deductions': _n(rows.fold<double>(0, (s, x) => s + (x['deductions_total'] as num))),
      'paid': rows.where(paid).length,
      'pending': rows.where((x) => !paid(x)).length,
      'missing_salary': rows.where((x) => x['missing_salary'] == true).length,
    },
  };
}

dynamic _payGenerate(DemoReq r) {
  final month = _monthParam(r);
  if (month.compareTo(_month()) > 0) throw DemoError('Payroll cannot be generated for a future month');
  final rows = _gather(month);
  final todo = rows.where((x) => x['missing_salary'] != true && (x['payment'] as Row?)?['status'] != 'paid').toList();
  for (final x in todo) {
    final fields = {'basic_salary': x['basic_salary'], 'overtime_amount': x['overtime_amount'], 'deductions_total': x['deductions_total'], 'net_payable': x['net_payable'], 'status': 'pending'};
    final ex = x['payment'] as Row?;
    if (ex != null) {
      _d.update('salary_payments', ex['id'], fields);
    } else {
      _d.insert('salary_payments', {'employee_id': (x['employee'] as Map)['id'], 'month': '$month-01', 'paid_on': null, 'transfer_ref': null, ...fields});
    }
  }
  return {'month': month, 'generated': todo.length, 'skipped_no_salary': rows.where((x) => x['missing_salary'] == true).length, 'already_paid': rows.where((x) => (x['payment'] as Row?)?['status'] == 'paid').length};
}

dynamic _payList(DemoReq r) {
  final month = r.query['month'];
  final status = r.query['status'];
  final rows = _d.table('salary_payments').where((p) {
    if (_isMonth(month) && p['month'] != '$month-01') return false;
    if ((status == 'pending' || status == 'paid') && p['status'] != status) return false;
    return true;
  });
  final sorted = _sortedBy(rows, 'month', desc: true);
  return _list(r, [for (final p in sorted) {...p, 'employee': _empBrief(p['employee_id'])}], searchIn: const ['employee.full_name']);
}

dynamic _payMark(DemoReq r) {
  final row = _d.byId('salary_payments', r.g(1));
  if (row == null) throw DemoError('Payslip not found', 404);
  if (row['status'] == 'paid') throw DemoError('This payslip is already paid', 409);
  final month = (row['month'] as String).substring(0, 7);
  final fresh = _gather(month, onlyEmp: row['employee_id'] as String);
  if (fresh.isEmpty || fresh.first['missing_salary'] == true) throw DemoError('No salary is set for this employee', 409);
  final f = fresh.first;
  final paidOn = _s(r.json['paid_on']) ?? _today();
  if (!_isDate(paidOn)) throw DemoError('Date must look like 2026-06-10');
  final ref = _s(r.json['transfer_ref']);
  final method = _s(r.json['method']) ?? 'bank_transfer';
  if (!_methods.contains(method)) throw DemoError('Invalid payment method');
  final netPay = f['net_payable'] as num;
  final bankId = netPay > 0 ? _funding(method, r.json['bank_account_id'], 'debit', netPay) : null;
  final updated = _d.update('salary_payments', row['id'], {'basic_salary': f['basic_salary'], 'overtime_amount': f['overtime_amount'], 'deductions_total': f['deductions_total'], 'net_payable': f['net_payable'], 'status': 'paid', 'paid_on': paidOn, 'transfer_ref': ref});
  if ((updated['net_payable'] as num) > 0) {
    _d.insert('financial_transactions', {
      'txn_date': paidOn,
      'description': 'Salary · ${_empName(row['employee_id'])} · $month',
      'party_type': 'employee',
      'party_id': row['employee_id'],
      'direction': 'debit',
      'amount': updated['net_payable'],
      'method': method,
      'transaction_ref': ref,
      'remarks': null,
      'bank_account_id': bankId,
      'created_by': 'user-1',
    });
  }
  return {...updated};
}

Row _dedOut(Row x) => {...x, 'employee': _empBrief(x['employee_id'])};

dynamic _dedList(DemoReq r) {
  final month = r.query['month'];
  final rows = _d.table('salary_deductions').where((x) => !_isMonth(month) || x['month'] == '$month-01');
  return _list(r, rows.map(_dedOut).toList(), searchIn: const ['reason', 'employee.full_name'], filters: const ['employee_id']);
}

void _assertMonthOpen(Object? emp, Object? monthStart) {
  if (_paymentFor(emp, '$monthStart')?['status'] == 'paid') throw DemoError('This month is already paid. Add the deduction to next month instead.', 409);
}

dynamic _dedCreate(DemoReq r) {
  final b = r.json;
  final emp = _s(b['employee_id']);
  final month = _s(b['month']);
  final kind = b['kind'];
  final amount = _numOf(b['amount']);
  final reason = _s(b['reason']);
  if (emp == null || _d.byId('employees', emp) == null) throw DemoError('Employee not found', 404);
  if (!_isMonth(month)) throw DemoError('Month must look like 2026-06');
  if (kind != 'advance' && kind != 'leave' && kind != 'other') throw DemoError('Invalid deduction type');
  if (amount == null || amount <= 0) throw DemoError('Amount must be greater than zero');
  if (reason == null || reason.length < 3) throw DemoError('Reason must be at least 3 characters');
  _assertMonthOpen(emp, '$month-01');
  final row = _d.insert('salary_deductions', {'employee_id': emp, 'month': '$month-01', 'kind': kind, 'amount': _n(amount), 'reason': reason, 'approved_by': D.e1});
  return _dedOut(row);
}

dynamic _dedDelete(DemoReq r) {
  final row = _d.byId('salary_deductions', r.g(1));
  if (row == null) throw DemoError('Deduction not found', 404);
  _assertMonthOpen(row['employee_id'], row['month']);
  _d.remove('salary_deductions', row['id']);
  return null;
}

dynamic _payMine(DemoReq r) {
  final rows = _d.table('salary_payments').where((p) => p['employee_id'] == D.e1 && p['status'] == 'paid');
  return _sortedBy(rows, 'month', desc: true).take(36).toList();
}

// ═════════════════════════════ REPORTS ═════════════════════════════

typedef _ReportBuilder = List<Row> Function(String from, String to, String month);

class _Report {
  _Report(this.title, this.columns, this.build, {this.ranged = false, this.monthly = false});
  final String title;
  final List<List<String>> columns; // [key, label]
  final _ReportBuilder build;
  final bool ranged, monthly;
}

String _videoClient(Row v) {
  final c = v['client'];
  if (c is Map && c['business_name'] != null) return '${c['business_name']}';
  return _clientName(v['client_id']);
}

String? _day10(Object? v) {
  final s = _s(v);
  if (s == null) return null;
  return s.substring(0, min(10, s.length));
}

Map<String, _Report> _reports() => {
      'clients': _Report('Clients & pending payments', [['code', 'Code'], ['name', 'Client'], ['status', 'Status'], ['videos_per_month', 'Videos / month'], ['package', 'Monthly package'], ['collected', 'Collected'], ['pending', 'Pending']], (from, to, month) {
        return [
          for (final c in _sortedBy(_d.table('clients'), 'business_name'))
            {'code': c['client_code'], 'name': c['business_name'] ?? c['display_name'] ?? c['name'], 'status': c['status'], 'videos_per_month': c['videos_per_month'], 'package': _numOf(c['monthly_package_amount']) ?? 0, 'collected': _numOf(c['collected_amount']) ?? 0, 'pending': _numOf(c['pending_amount']) ?? 0},
        ];
      }),
      'videos': _Report('Video pipeline', [['title', 'Video'], ['client', 'Client'], ['stage', 'Stage'], ['deadline', 'Editing deadline'], ['expected', 'Expected delivery'], ['delivered', 'Delivered on'], ['revisions', 'Revisions']], (from, to, month) {
        return [
          for (final v in _d.table('videos').where((v) {
            final c = _day10(v['created_at']);
            return c == null || (c.compareTo(from) >= 0 && c.compareTo(to) <= 0);
          }))
            {'title': v['title'], 'client': _videoClient(v), 'stage': v['stage'], 'deadline': v['editing_deadline'], 'expected': v['expected_delivery_date'], 'delivered': v['delivery_date'], 'revisions': v['revision_count']},
        ];
      }, ranged: true),
      'delayed': _Report('Delayed deliveries', [['title', 'Video'], ['client', 'Client'], ['stage', 'Stage'], ['expected', 'Expected delivery'], ['days_late', 'Days late']], (from, to, month) {
        final today = _today();
        final late = _sortedBy(_d.table('videos').where((v) => v['stage'] != 'delivered' && _day10(v['expected_delivery_date']) != null && _day10(v['expected_delivery_date'])!.compareTo(today) < 0), 'expected_delivery_date');
        return [
          for (final v in late)
            {'title': v['title'], 'client': _videoClient(v), 'stage': v['stage'], 'expected': v['expected_delivery_date'], 'days_late': DateTime.parse('${today}T00:00:00Z').difference(DateTime.parse('${_day10(v['expected_delivery_date'])}T00:00:00Z')).inDays},
        ];
      }),
      'income': _Report('Income & expenses ledger', [['date', 'Date'], ['type', 'Type'], ['description', 'Description'], ['method', 'Method'], ['reference', 'Reference'], ['amount', 'Amount']], (from, to, month) {
        final rows = _d.table('financial_transactions').where((t) => (t['txn_date'] as String).compareTo(from) >= 0 && (t['txn_date'] as String).compareTo(to) <= 0);
        return [
          for (final t in _sortedBy(rows, 'txn_date', desc: true)) {'date': t['txn_date'], 'type': t['direction'] == 'credit' ? 'Income' : 'Expense', 'description': t['description'], 'method': t['method'], 'reference': t['transaction_ref'], 'amount': _numOf(t['amount']) ?? 0},
        ];
      }, ranged: true),
      'receivables': _Report('Outstanding invoices', [['number', 'Invoice'], ['client', 'Client'], ['status', 'Status'], ['due', 'Due date'], ['total', 'Total'], ['paid', 'Paid'], ['balance', 'Balance']], (from, to, month) {
        _refreshOverdue();
        final out = <Row>[];
        for (final i in _sortedBy(_d.table('invoices').where((i) => i['status'] != 'cancelled'), 'due_date')) {
          final paid = _netPaid(_paymentsOf(i['id']));
          final bal = _outstanding(_numOf(i['total_amount']) ?? 0, paid);
          if (bal > 0) out.add({'number': i['invoice_number'], 'client': _clientName(i['client_id']), 'status': i['status'], 'due': i['due_date'], 'total': _numOf(i['total_amount']) ?? 0, 'paid': paid, 'balance': bal});
        }
        return out;
      }),
      'attendance': _Report('Monthly attendance', [['name', 'Employee'], ['present', 'Days present'], ['leave', 'Leave days'], ['late', 'Late days'], ['early', 'Early exits'], ['worked', 'Hours worked'], ['overtime_hours', 'Overtime hours'], ['overtime_amount', 'Overtime ₹'], ['permission_hours', 'Permission hours']], (from, to, month) {
        return [
          for (final s in _attendanceItems(month))
            {'name': s['name'], 'present': s['days_present'], 'leave': s['leave_days'], 'late': s['late_days'], 'early': s['early_leave_days'], 'worked': _n((s['worked_minutes'] as num) / 60), 'overtime_hours': _n((s['overtime_minutes'] as num) / 60), 'overtime_amount': s['overtime_amount'], 'permission_hours': s['permission_hours']},
        ];
      }, monthly: true),
      'payroll': _Report('Payroll register', [['name', 'Employee'], ['basic', 'Basic'], ['overtime', 'Overtime'], ['deductions', 'Deductions'], ['net', 'Net payable'], ['status', 'Status'], ['paid_on', 'Paid on']], (from, to, month) {
        return [
          for (final p in _d.table('salary_payments').where((p) => p['month'] == '$month-01'))
            {'name': _empName(p['employee_id']), 'basic': _numOf(p['basic_salary']) ?? 0, 'overtime': _numOf(p['overtime_amount']) ?? 0, 'deductions': _numOf(p['deductions_total']) ?? 0, 'net': _numOf(p['net_payable']) ?? 0, 'status': p['status'], 'paid_on': p['paid_on']},
        ];
      }, monthly: true),
      'equipment': _Report('Equipment register', [['code', 'Code'], ['name', 'Name'], ['category', 'Category'], ['status', 'Status'], ['condition', 'Condition'], ['price', 'Purchase price'], ['holder', 'Issued to'], ['due', 'Return due']], (from, to, month) {
        return [
          for (final e in _sortedBy(_d.table('equipment'), 'equipment_code'))
            () {
              final open = _openAssign(e['id']);
              return <String, dynamic>{'code': e['equipment_code'], 'name': e['name'], 'category': e['category'], 'status': e['status'], 'condition': e['condition'], 'price': e['purchase_price'] == null ? null : _numOf(e['purchase_price']), 'holder': open == null ? null : (open['employee_id'] != null ? _empName(open['employee_id']) : open['team']), 'due': open?['expected_return_date']};
            }(),
        ];
      }),
    };

dynamic _reportCatalogue(DemoReq r) => [
      for (final e in _reports().entries) {'key': e.key, 'title': e.value.title, 'ranged': e.value.ranged, 'monthly': e.value.monthly},
    ];

String _csvCell(Object? v) {
  if (v == null) return '';
  var s = '$v';
  if (v is! num && RegExp(r'^[=+\-@\t\r]').hasMatch(s)) s = "'$s";
  return RegExp(r'[",\n\r]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}

dynamic _reportRun(DemoReq r) {
  final key = r.g(1);
  final def = _reports()[key];
  if (def == null) throw DemoError('Unknown report', 404);
  final today = _today();
  final from = _isDate(r.query['from']) ? r.query['from']! : _addDays(today, -30);
  final to = _isDate(r.query['to']) ? r.query['to']! : today;
  if (from.compareTo(to) > 0) throw DemoError('The start date is after the end date');
  final month = _isMonth(r.query['month']) ? r.query['month']! : _month();
  final rows = def.build(from, to, month);
  if (r.query['format'] == 'csv' || r.query['csv'] == '1') {
    final head = def.columns.map((c) => _csvCell(c[1])).join(',');
    final body = rows.map((row) => def.columns.map((c) => _csvCell(row[c[0]])).join(','));
    return {'filename': '$key-$today.csv', 'csv': [head, ...body].join('\r\n'), 'rows': rows.length};
  }
  return {
    'key': key,
    'title': def.title,
    'columns': [for (final c in def.columns) {'key': c[0], 'label': c[1]}],
    'rows': rows,
    'truncated': rows.length >= 5000,
  };
}

// ═════════════════════════════ ROUTES ═════════════════════════════

const _id = r'([^/]+)';

List<DemoRoute> operationsRoutes() => [
      // attendance
      DemoRoute('GET', r'/attendance/today', _attToday),
      DemoRoute('GET', r'/attendance/report', _attReport),
      DemoRoute('GET', r'/attendance', _attList),
      DemoRoute('POST', r'/attendance/check-in', _checkIn),
      DemoRoute('POST', r'/attendance/check-out', _checkOut),
      DemoRoute('POST', r'/attendance/manual', _attManual),
      // leave
      DemoRoute('GET', r'/leave/leaves', (r) => _reqList(r, 'leave_requests', 'leave_date')),
      DemoRoute('POST', r'/leave/leaves', _leaveCreate),
      DemoRoute('PATCH', '/leave/leaves/$_id/decision', _leaveDecide),
      DemoRoute('PATCH', '/leave/leaves/$_id/cancel', (r) => _reqCancel(r, 'leave_requests')),
      DemoRoute('GET', r'/leave/permissions/usage', _permUsage),
      DemoRoute('GET', r'/leave/permissions', (r) => _reqList(r, 'permission_requests', 'request_date')),
      DemoRoute('POST', r'/leave/permissions', _permCreate),
      DemoRoute('PATCH', '/leave/permissions/$_id/decision', _permDecide),
      DemoRoute('PATCH', '/leave/permissions/$_id/cancel', (r) => _reqCancel(r, 'permission_requests')),
      // equipment (fixed paths first)
      DemoRoute('GET', r'/equipment/summary', _eqSummary),
      DemoRoute('GET', r'/equipment/mine', _eqMine),
      DemoRoute('GET', r'/equipment', _eqList),
      DemoRoute('GET', '/equipment/$_id', _eqDetail),
      DemoRoute('POST', r'/equipment', _eqCreate),
      DemoRoute('PUT', '/equipment/$_id', _eqUpdate),
      DemoRoute('DELETE', '/equipment/$_id', _eqDelete),
      DemoRoute('POST', '/equipment/$_id/issue', _eqIssue),
      DemoRoute('POST', '/equipment/$_id/return', _eqReturn),
      DemoRoute('POST', '/equipment/$_id/maintenance', _eqMaintenance),
      // accounts
      DemoRoute('GET', r'/accounts/summary', _accSummary),
      DemoRoute('GET', r'/accounts/funding-sources', _fundingSources),
      DemoRoute('GET', r'/accounts/cash', _cashList),
      DemoRoute('POST', r'/accounts/cash', _cashCreate),
      DemoRoute('GET', r'/accounts/invoices', _invList),
      DemoRoute('GET', '/accounts/invoices/$_id', (r) => _invOut(_invGet(r.g(1)))),
      DemoRoute('POST', r'/accounts/invoices', _invCreate),
      DemoRoute('PUT', '/accounts/invoices/$_id', _invUpdate),
      DemoRoute('PATCH', '/accounts/invoices/$_id/cancel', _invCancel),
      DemoRoute('POST', '/accounts/invoices/$_id/payments', _payCreate),
      DemoRoute('GET', r'/accounts/transactions', _txnList),
      DemoRoute('POST', r'/accounts/transactions', _txnCreate),
      DemoRoute('GET', '/accounts/bank-accounts/$_id/statement', _bankStatement),
      DemoRoute('GET', r'/accounts/bank-accounts', _bankList),
      DemoRoute('POST', r'/accounts/bank-accounts', _bankCreate),
      DemoRoute('PATCH', '/accounts/bank-accounts/$_id/active', _bankActive),
      // payroll (fixed paths first)
      DemoRoute('GET', r'/payroll/preview', _payPreview),
      DemoRoute('GET', r'/payroll/mine', _payMine),
      DemoRoute('GET', r'/payroll/deductions', _dedList),
      DemoRoute('POST', r'/payroll/deductions', _dedCreate),
      DemoRoute('DELETE', '/payroll/deductions/$_id', _dedDelete),
      DemoRoute('POST', r'/payroll/generate', _payGenerate),
      DemoRoute('GET', r'/payroll', _payList),
      DemoRoute('PATCH', '/payroll/$_id/pay', _payMark),
      DemoRoute('PATCH', '/payroll/$_id', _payMark),
      // reports
      DemoRoute('GET', r'/reports', _reportCatalogue),
      DemoRoute('GET', '/reports/$_id', _reportRun),
    ];

// ═════════════════════════════ SEED ═════════════════════════════

const _basic = <String, num>{D.e1: 85000, D.e2: 55000, D.e3: 32000, D.e4: 38000, D.e5: 34000, D.e6: 42000, D.e7: 30000, D.e8: 28000};

void seedOperations() {
  final rnd = Random(21);
  _seedBanks();
  _seedAttendance(rnd);
  _seedLeave();
  _seedEquipment();
  _seedInvoices();
  _seedLedger(rnd);
  _seedPayroll(rnd);
  _seedFunding();
}

/// Cash entries + make sure no funding source starts negative.
void _seedFunding() {
  final today = _today();
  // Banks: raise opening balances so the current balance is at least a healthy buffer.
  const floors = {'bank-1': 150000.0, 'bank-2': 80000.0};
  for (final a in _d.table('company_bank_accounts')) {
    final floor = floors[a['id']] ?? 0;
    final bal = _bankBalance(a);
    if (bal < floor) a['opening_balance'] = _n((_numOf(a['opening_balance']) ?? 0) + (floor - bal).ceilToDouble());
  }
  // Cash: seeded cash transactions first, then owner entries sized so the balance is positive.
  var ledgerCash = 0.0;
  for (final t in _d.table('financial_transactions').where((t) => t['method'] == 'cash')) {
    ledgerCash += (t['direction'] == 'credit' ? 1 : -1) * (_numOf(t['amount']) ?? 0);
  }
  final opening = max(50000, ((-ledgerCash + 20000) / 1000).ceil() * 1000);
  Row entry(int n, int daysAgo, String kind, num amount, String note) => {'id': 'cash-$n', 'entry_date': _addDays(today, -daysAgo), 'kind': kind, 'amount': amount, 'source_note': note, 'created_at': _stamp(_addDays(today, -daysAgo), 9 + n), 'updated_at': _stamp(_addDays(today, -daysAgo), 9 + n)};
  _d.seed('cash_entries', [
    entry(3, 6, 'withdraw', 2000, 'Deposited to bank'),
    entry(2, 12, 'add', 5000, 'Owner added'),
    entry(1, 20, 'add', opening, 'Owner added opening cash'),
  ]);
}

String _stamp(String day, [int hour = 10]) => '${day}T${_two(hour)}:00:00.000Z';

void _seedBanks() {
  final old = _stamp(_addDays(_today(), -400));
  _d.seed('company_bank_accounts', [
    {'id': 'bank-1', 'bank_name': 'HDFC Bank', 'account_holder': 'Digital MS Marketing Pvt Ltd', 'account_last4': '4321', 'ifsc_code': 'HDFC0001234', 'branch': 'Anna Nagar, Chennai', 'account_type': 'current', 'opening_balance': 250000, 'is_active': true, 'created_at': old, 'updated_at': old},
    {'id': 'bank-2', 'bank_name': 'ICICI Bank', 'account_holder': 'Digital MS Marketing Pvt Ltd', 'account_last4': '7788', 'ifsc_code': 'ICIC0004567', 'branch': 'T. Nagar, Chennai', 'account_type': 'current', 'opening_balance': 120000, 'is_active': true, 'created_at': _stamp(_addDays(_today(), -399)), 'updated_at': old},
  ]);
}

void _seedAttendance(Random rnd) {
  final att = <Row>[], ot = <Row>[];
  final today = _today();
  final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
  var day = '${_shiftMonth(_month(), -1)}-01';
  while (day.compareTo(today) <= 0) {
    if (DateTime.parse('${day}T00:00:00Z').weekday != DateTime.sunday) {
      for (final e in D.employees) {
        final isToday = day == today;
        if (isToday && e == D.e1) continue;
        final roll = rnd.nextInt(100);
        String? ci, co;
        var status = 'present';
        if (!isToday && roll < 4) {
          status = 'absent';
        } else if (!isToday && roll < 8) {
          status = 'half_day';
          ci = _atMinutes(day, _startMin + 5);
          co = _atMinutes(day, 13 * 60 + 30);
        } else {
          final delta = rnd.nextInt(100) < 65 ? rnd.nextInt(9) - 8 : 1 + rnd.nextInt(40);
          final inMin = _startMin + delta;
          final w = rnd.nextInt(100);
          final worked = w < 12 ? 400 + rnd.nextInt(70) : (w < 30 ? 520 + rnd.nextInt(90) : 486 + rnd.nextInt(15));
          ci = _atMinutes(day, inMin);
          co = isToday ? null : _atMinutes(day, inMin + worked);
          if (DateTime.parse(ci).millisecondsSinceEpoch > nowMs) continue; // not in yet today
        }
        final row = _attBlank(e, day, ci: ci, co: co, status: status);
        row.addAll(_computeDay(ci, co));
        att.add(row);
        final mins = row['overtime_minutes'] as int;
        if (mins > 0) ot.add({'id': _d.newId(), 'employee_id': e, 'work_date': day, 'overtime_minutes': mins, 'rate_per_hour': _rate, 'amount': _otAmount(mins)});
      }
    }
    day = _addDays(day, 1);
  }
  att.sort((a, b) => '${b['work_date']}'.compareTo('${a['work_date']}'));
  _d.seed('attendance', att);
  _d.seed('overtime_records', ot);
}

void _seedLeave() {
  final today = _today();
  String ago(int n) => _addDays(today, -n);
  String ahead(int n) => _addDays(today, n);
  String dom(int n) {
    final d = '${_month()}-${_two(n)}';
    return d.compareTo(today) > 0 ? today : d;
  }

  Row leave(String emp, String date, String reason, String status, {String? note}) => {
        'id': _d.newId(),
        'employee_id': emp,
        'leave_type': 'casual',
        'leave_date': date,
        'reason': reason,
        'status': status,
        'decided_by': status == 'pending' || status == 'cancelled' ? null : 'user-1',
        'decided_at': status == 'pending' || status == 'cancelled' ? null : _stamp(_addDays(date, -1)),
        'decision_note': note,
        'created_at': _stamp(_addDays(date, -3)),
        'updated_at': _stamp(_addDays(date, -3)),
      };
  final leaves = [
    leave(D.e1, ahead(6), 'Family function out of town', 'pending'),
    leave(D.e2, ahead(3), 'Medical check-up', 'pending'),
    leave(D.e3, ahead(4), 'Sister\'s engagement', 'pending'),
    leave(D.e1, ago(12), 'Personal work', 'approved', note: 'Approved'),
    leave(D.e4, ago(5), 'Fever and rest', 'approved'),
    leave(D.e7, ago(15), 'Home town visit', 'approved'),
    leave(D.e5, ago(9), 'Attending a wedding', 'rejected', note: 'Client deadline that week, please reschedule'),
    leave(D.e6, ago(2), 'Plans changed', 'cancelled'),
  ];
  _d.seed('leave_requests', leaves);
  for (final l in leaves.where((l) => l['status'] == 'approved')) {
    _markLeave(l['employee_id'] as String, l['leave_date'] as String);
  }

  Row perm(String emp, String date, num hours, String reason, String status, {String? note, bool deduction = false}) => {
        'id': _d.newId(),
        'employee_id': emp,
        'request_date': date,
        'hours': hours,
        'reason': reason,
        'status': status,
        'decided_by': status == 'pending' ? null : 'user-1',
        'decided_at': status == 'pending' ? null : _stamp(date),
        'decision_note': note,
        'deduction_applied': deduction,
        'created_at': _stamp(date, 8),
        'updated_at': _stamp(date, 8),
      };
  _d.seed('permission_requests', [
    perm(D.e1, dom(2), 1, 'Bank work', 'approved'),
    perm(D.e1, dom(3), 0.5, 'Courier collection', 'approved'),
    perm(D.e2, ahead(1), 1, 'Parent-teacher meeting', 'pending'),
    perm(D.e3, dom(3), 1, 'Vehicle service', 'approved'),
    perm(D.e4, ago(6), 0.5, 'Dentist appointment', 'rejected', note: 'Shoot schedule clash'),
    perm(D.e5, dom(2), 1, 'Passport office', 'approved'),
    perm(D.e5, dom(3), 1, 'Property registration', 'approved'),
    perm(D.e5, dom(4), 1, 'Hospital visit', 'approved'),
    perm(D.e5, today, 1, 'Pick up relatives', 'pending'),
    perm(D.e6, ago(1), 1, 'Electricity board', 'cancelled'),
  ]);
}

void _seedEquipment() {
  final today = _today();
  String ago(int n) => _addDays(today, -n);
  Row eq(int n, String name, String cat, String? brand, String? model, String? serial, int boughtAgo, num? price, String cond, String status, {String? remarks}) => {
        'id': 'eq-$n',
        'equipment_code': 'EQ-${n.toString().padLeft(4, '0')}',
        'name': name,
        'category': cat,
        'brand': brand,
        'model': model,
        'serial_number': serial,
        'purchase_date': ago(boughtAgo),
        'purchase_price': price,
        'condition': cond,
        'status': status,
        'remarks': remarks,
        'created_at': _stamp(ago(boughtAgo)),
        'updated_at': _stamp(ago(boughtAgo)),
      };
  // newest first, like the real list
  final items = [
    eq(10, 'Godox SL-60W LED Light', 'light', 'Godox', 'SL-60W', 'GDX60-5521', 40, 9500, 'good', 'assigned'),
    eq(9, 'Sony NP-FZ100 Battery', 'battery', 'Sony', 'NP-FZ100', null, 90, 6200, 'fair', 'lost', remarks: 'Misplaced after outdoor shoot'),
    eq(8, 'SanDisk Extreme Pro 256GB', 'memory_card', 'SanDisk', 'Extreme Pro 256GB', 'SD256-0098', 110, 7800, 'good', 'available'),
    eq(7, 'DJI RS 3 Gimbal', 'gimbal', 'DJI', 'RS 3', 'RS3-77120', 150, 42000, 'poor', 'damaged'),
    eq(6, 'Aputure 300d II Light', 'light', 'Aputure', '300d II', 'AP300-3341', 200, 78000, 'fair', 'under_maintenance'),
    eq(5, 'Rode Wireless GO II', 'microphone', 'Rode', 'Wireless GO II', 'RWG2-1180', 240, 24500, 'good', 'available'),
    eq(4, 'Manfrotto Video Tripod', 'tripod', 'Manfrotto', 'MVK502', null, 280, 31000, 'good', 'assigned'),
    eq(3, 'Canon EOS R6 Mark II', 'camera', 'Canon', 'EOS R6 II', 'CR6-90021', 320, 215000, 'good', 'available'),
    eq(2, 'Sony FE 24-70mm f/2.8 GM II', 'lens', 'Sony', 'SEL2470GM2', 'SL2470-4412', 360, 175000, 'good', 'assigned'),
    eq(1, 'Sony A7 IV Camera', 'camera', 'Sony', 'ILCE-7M4', 'SA7M4-10233', 400, 245000, 'good', 'assigned', remarks: 'Primary shoot camera'),
  ];
  _d.seed('equipment', items);

  Row asg(int eqN, String? emp, String? team, int issueAgo, int? dueIn, int? returnedAgo, {String? damage}) => {
        'id': _d.newId(),
        'equipment_id': 'eq-$eqN',
        'employee_id': emp,
        'team': team,
        'issue_date': ago(issueAgo),
        'expected_return_date': dueIn == null ? null : _addDays(today, dueIn),
        'actual_return_date': returnedAgo == null ? null : ago(returnedAgo),
        'damage_details': damage,
        'created_at': _stamp(ago(issueAgo)),
        'updated_at': _stamp(ago(issueAgo)),
      };
  _d.seed('equipment_assignments', [
    asg(1, D.e3, null, 8, 10, null),
    asg(2, D.e3, null, 20, -6, null), // overdue by 6 days
    asg(4, D.e1, null, 5, 14, null), // the signed-in user's own kit
    asg(10, null, 'Reels Team', 12, null, null),
    asg(3, D.e4, null, 45, -25, 28),
    asg(3, D.e3, null, 100, -80, 82),
    asg(5, D.e3, null, 60, -50, 49),
    asg(7, D.e3, null, 70, -55, 52, damage: 'Gimbal motor jams on the pan axis after a fall during outdoor shoot'),
    asg(9, D.e6, null, 120, -100, 95, damage: 'Reported lost after outdoor shoot'),
  ]);

  _d.seed('equipment_maintenance', [
    {'id': _d.newId(), 'equipment_id': 'eq-6', 'maintenance_date': ago(6), 'description': 'Fan noise and flicker at high output, sent to service centre', 'cost': 4500, 'created_at': _stamp(ago(6)), 'updated_at': _stamp(ago(6))},
    {'id': _d.newId(), 'equipment_id': 'eq-1', 'maintenance_date': ago(120), 'description': 'Sensor cleaning and firmware update', 'cost': 1800, 'created_at': _stamp(ago(120)), 'updated_at': _stamp(ago(120))},
    {'id': _d.newId(), 'equipment_id': 'eq-7', 'maintenance_date': ago(50), 'description': 'Motor inspection after fall (quote only)', 'cost': 2500, 'created_at': _stamp(ago(50)), 'updated_at': _stamp(ago(50))},
  ]);
}

void _seedInvoices() {
  final today = _today();
  _d.seed('invoices', []);
  _d.seed('client_payments', []);
  _d.seed('financial_transactions', []);
  var seq = 0;
  // (client, daysAgo, dueInDays, total, cancelled, payments[(amount, kind, method, paidDaysAgo)])
  final specs = <(String, int, int, num, bool, List<(num, String, String, int)>)>[
    (D.c1, 88, 15, 45000, false, [(45000, 'payment', 'bank_transfer', 80)]),
    (D.c2, 85, 15, 30000, false, [(30000, 'payment', 'upi', 75)]),
    (D.c5, 70, 15, 80000, false, [(80000, 'payment', 'bank_transfer', 60)]),
    (D.c3, 60, 20, 60000, false, [(60000, 'payment', 'bank_transfer', 45)]),
    (D.c1, 58, 15, 45000, false, [(45000, 'payment', 'bank_transfer', 50)]),
    (D.c2, 55, 15, 30000, false, [(10000, 'advance', 'gpay', 55), (20000, 'payment', 'upi', 40)]),
    (D.c4, 40, 15, 25000, false, [(25000, 'payment', 'cash', 30)]),
    (D.c5, 35, 10, 80000, false, [(30000, 'payment', 'bank_transfer', 30)]), // overdue, partly paid
    (D.c3, 30, 15, 60000, false, []), // overdue
    (D.c1, 27, 15, 45000, false, [(45000, 'payment', 'bank_transfer', 20)]),
    (D.c2, 25, 15, 30000, false, [(15000, 'payment', 'gpay', 18)]), // overdue, partly paid
    (D.c4, 20, 15, 25000, true, []), // cancelled
    (D.c4, 12, 30, 20000, false, [(20000, 'payment', 'upi', 10), (2000, 'refund', 'upi', 4)]), // partial after refund
    (D.c4, 10, 20, 25000, false, []), // pending
    (D.c3, 5, 30, 60000, false, [(20000, 'advance', 'bank_transfer', 4)]), // partial
    (D.c5, 3, 30, 80000, false, []), // pending
    (D.c1, 2, 30, 45000, false, []), // pending
  ];
  for (final s in specs) {
    seq++;
    final date = _addDays(today, -s.$2);
    final due = _addDays(date, s.$3);
    final id = 'inv-$seq';
    double paid = 0;
    for (final p in s.$6) {
      final on = _addDays(today, -min(p.$4, s.$2));
      paid += p.$2 == 'refund' ? -p.$1 : p.$1;
      _d.table('client_payments').add({'id': 'pay-$seq-${p.$4}', 'invoice_id': id, 'amount': p.$1, 'kind': p.$2, 'method': p.$3, 'transaction_ref': p.$3 == 'cash' ? null : 'REF${200000 + seq * 137 + p.$4}', 'paid_on': on, 'created_at': _stamp(on, 11), 'updated_at': _stamp(on, 11)});
      _d.table('financial_transactions').add({
        'id': 'txn-pay-$seq-${p.$4}',
        'txn_date': on,
        'description': '${p.$2 == 'refund' ? 'Refund' : 'Payment'} · ${_nextInvoiceNumber(date)}',
        'party_type': 'client',
        'party_id': s.$1,
        'direction': p.$2 == 'refund' ? 'debit' : 'credit',
        'amount': p.$1,
        'method': p.$3,
        'transaction_ref': null,
        'remarks': null,
        'bank_account_id': p.$3 == 'cash' ? null : (p.$3 == 'bank_transfer' ? 'bank-1' : 'bank-2'),
        'created_by': 'user-1',
        'created_at': _stamp(on, 11),
        'updated_at': _stamp(on, 11),
      });
    }
    _d.table('invoices').add({
      'id': id,
      'client_id': s.$1,
      'project_id': null,
      'package_amount': s.$4,
      'total_amount': s.$4,
      'invoice_date': date,
      'due_date': due,
      'status': _invoiceStatus(s.$4, paid, due, today, cancelled: s.$5),
      'invoice_number': _nextInvoiceNumber(date),
      'created_at': _stamp(date, 9),
      'updated_at': _stamp(date, 9),
    });
  }
  // fix descriptions' invoice numbers (computed before the invoice row existed)
  for (final t in _d.table('financial_transactions')) {
    final m = RegExp(r'^txn-pay-(\d+)-').firstMatch('${t['id']}');
    if (m == null) continue;
    final inv = _d.byId('invoices', 'inv-${m.group(1)}');
    final kind = '${t['description']}'.startsWith('Refund') ? 'Refund' : 'Payment';
    t['description'] = '$kind · ${inv?['invoice_number']}';
  }
}

void _seedLedger(Random rnd) {
  final today = _today();
  final txns = _d.table('financial_transactions');
  String dayOf(int k, int n) {
    final m = _shiftMonth(_month(), -k);
    final d = '$m-${_two(n)}';
    return d.compareTo(today) > 0 ? today : d;
  }

  void add(String date, String dir, num amount, String desc, String method, {String? party, String? bank, String? ref}) {
    txns.add({'id': _d.newId(), 'txn_date': date, 'description': desc, 'party_type': party, 'party_id': null, 'direction': dir, 'amount': amount, 'method': method, 'transaction_ref': ref, 'remarks': null, 'bank_account_id': bank, 'created_by': 'user-1', 'created_at': _stamp(date, 12), 'updated_at': _stamp(date, 12)});
  }

  final salaryTotal = _basic.values.fold<num>(0, (s, v) => s + v);
  for (var k = 5; k >= 0; k--) {
    add(dayOf(k, 3), 'credit', 55000 + rnd.nextInt(15) * 1000, 'Monthly retainer · social media management', 'bank_transfer', party: 'client', bank: 'bank-1', ref: 'NEFT${300000 + k * 91}');
    add(dayOf(k, 14), 'credit', 18000 + rnd.nextInt(8) * 1000, 'Ad campaign management fee', 'upi', party: 'client', bank: 'bank-2');
    add(dayOf(k, 1), 'debit', 35000, 'Office rent', 'bank_transfer', party: 'vendor', bank: 'bank-1', ref: 'RENT${k}2026');
    add(dayOf(k, 5), 'debit', 6500 + rnd.nextInt(20) * 100, 'Internet & electricity', 'upi', party: 'vendor', bank: 'bank-2');
    add(dayOf(k, 8), 'debit', 12400, 'Software subscriptions (Adobe, Canva, Meta tools)', 'bank_transfer', party: 'vendor', bank: 'bank-1');
    add(dayOf(k, 12), 'debit', 7000 + rnd.nextInt(6) * 500, 'Freelancer payout · voice-over & motion graphics', 'upi', party: 'other', bank: 'bank-2');
    add(dayOf(k, 20), 'debit', 4000 + rnd.nextInt(10) * 400, 'Travel & shoot logistics', 'cash', party: 'other');
    if (k >= 4) add(dayOf(k, 28), 'debit', salaryTotal, 'Salaries · ${_shiftMonth(_month(), -k)}', 'bank_transfer', party: 'employee', bank: 'bank-1');
  }
  add(dayOf(3, 18), 'debit', 215000, 'Equipment purchase · Canon EOS R6 Mark II', 'bank_transfer', party: 'vendor', bank: 'bank-1', ref: 'EQP3321');
}

void _seedPayroll(Random rnd) {
  final today = _today();
  final month = _month();
  if (_d.table('employee_salary').isEmpty) {
    _d.seed('employee_salary', [
      for (final e in D.employees) {'id': 'sal-$e', 'employee_id': e, 'basic_salary': _basic[e], 'effective_from': _addDays(today, -400), 'created_at': _stamp(_addDays(today, -400)), 'updated_at': _stamp(_addDays(today, -400))},
    ]);
  }
  final ded = <Row>[];
  void addDed(String emp, String m, String kind, num amount, String reason, int daysAgo) {
    ded.add({'id': _d.newId(), 'employee_id': emp, 'month': '$m-01', 'kind': kind, 'amount': amount, 'reason': reason, 'approved_by': D.e1, 'created_at': _stamp(_addDays(today, -daysAgo)), 'updated_at': _stamp(_addDays(today, -daysAgo))});
  }

  final prev = _shiftMonth(month, -1);
  // newest first
  addDed(D.e6, month, 'leave', 1500, 'Unpaid leave adjustment', 2);
  addDed(D.e4, month, 'advance', 3000, 'Festival advance, recovered this month', 4);
  addDed(D.e3, month, 'other', 500, 'Late return of rented lens cap', 6);
  addDed(D.e8, prev, 'advance', 2000, 'Medical advance', 35);
  _d.seed('salary_deductions', ded);

  final pays = <Row>[];
  final txns = _d.table('financial_transactions');
  for (var k = 3; k >= 1; k--) {
    final m = _shiftMonth(month, -k);
    final end = _monthEnd(m);
    double total = 0;
    for (final e in D.employees) {
      final basic = _basic[e]!;
      final otAmt = (rnd.nextInt(7) * 150).toDouble();
      final d = (m == prev && e == D.e8) ? 2000 : 0;
      final net = basic + otAmt - d;
      total += net;
      pays.add({'id': 'slip-$k-$e', 'employee_id': e, 'month': '$m-01', 'basic_salary': basic, 'overtime_amount': _n(otAmt), 'deductions_total': d, 'net_payable': _n(net), 'status': 'paid', 'paid_on': end, 'transfer_ref': 'NEFT${500000 + k * 1000 + int.parse(e.substring(4))}', 'created_at': _stamp(end), 'updated_at': _stamp(end)});
    }
    txns.add({'id': _d.newId(), 'txn_date': end, 'description': 'Salaries · $m', 'party_type': 'employee', 'party_id': null, 'direction': 'debit', 'amount': _n(total), 'method': 'bank_transfer', 'transaction_ref': null, 'remarks': null, 'bank_account_id': 'bank-1', 'created_by': 'user-1', 'created_at': _stamp(end, 13), 'updated_at': _stamp(end, 13)});
  }

  // current month: pending payslips, as "Generate payslips" would create them
  final start = '$month-01', end = _monthEnd(month);
  for (final e in D.employees) {
    final ot = _d.table('overtime_records').where((o) => o['employee_id'] == e && (o['work_date'] as String).compareTo(start) >= 0 && (o['work_date'] as String).compareTo(end) <= 0).fold<double>(0, (s, o) => s + (_numOf(o['amount']) ?? 0));
    final dd = ded.where((x) => x['employee_id'] == e && x['month'] == start).fold<double>(0, (s, x) => s + (_numOf(x['amount']) ?? 0));
    final slip = _payslip(_basic[e]!, ot, dd)..remove('shortfall');
    pays.add({'id': 'slip-0-$e', 'employee_id': e, 'month': start, ...slip, 'status': 'pending', 'paid_on': null, 'transfer_ref': null, 'created_at': _stamp(today), 'updated_at': _stamp(today)});
  }
  _d.seed('salary_payments', pays.reversed.toList());
}
