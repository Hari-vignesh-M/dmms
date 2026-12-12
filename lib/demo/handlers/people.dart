import '../demo_db.dart';
import '../demo_ids.dart';

// People & platform handlers: auth, access control, org, employees, clients, settings,
// audit log, notifications and the dashboard summary.

DemoDb get _db => DemoDb.I;

const _actions = ['view', 'create', 'edit', 'delete', 'approve', 'export', 'assign'];

const _modules = <(String, String)>[
  ('dashboard', 'Dashboard'),
  ('employees', 'Employees'),
  ('departments', 'Departments & Designations'),
  ('roles_permissions', 'Roles & Permissions'),
  ('clients', 'Clients'),
  ('projects', 'Projects'),
  ('videos', 'Videos'),
  ('cameraman', 'Cameraman Team'),
  ('editing', 'Video Editing'),
  ('meta', 'Meta Marketing'),
  ('coordinator', 'Coordinator'),
  ('delivery', 'Delivery Tracking'),
  ('attendance', 'Attendance'),
  ('leave', 'Leave & Permission'),
  ('equipment', 'Equipment'),
  ('accounts', 'Accounts'),
  ('payroll', 'Payroll'),
  ('reports', 'Reports'),
  ('notifications', 'Notifications'),
  ('audit_logs', 'Audit Logs'),
  ('settings', 'Settings'),
  ('employee_sensitive', 'Employee Salary & Bank Details'),
  ('finance_bank', 'Company Bank Accounts'),
];

final _keyRe = RegExp(r'^[a-z_]+:(view|create|edit|delete|approve|export|assign)$');
final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

List<String> get _allPerms => [for (final m in _modules) for (final a in _actions) '${m.$1}:$a'];

String _iso(DateTime d) => d.toUtc().toIso8601String();
String _ago({int days = 0, int hours = 0, int minutes = 0}) => _iso(DateTime.now().subtract(Duration(days: days, hours: hours, minutes: minutes)));
String _ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _dayAgo(int days) => _ymd(DateTime.now().subtract(Duration(days: days)));
String _dayAhead(int days) => _ymd(DateTime.now().add(Duration(days: days)));

String? _s(Object? v) {
  if (v == null) return null;
  final t = '$v'.trim();
  return t.isEmpty ? null : t;
}

num _num(Object? v) => v is num ? v : (num.tryParse('$v') ?? 0);

Map<String, dynamic>? _ref(Row? r, List<String> keys) => r == null ? null : {for (final k in keys) k: r[k]};

// ───────────────────────── helpers ─────────────────────────

void _audit(String action, String entity, String? entityId, {Object? before, Object? after}) {
  final me = _db.byId('employees', D.e1);
  _db.insert('audit_logs', {
    'actor_id': D.e1,
    'actor_email': me?['email'] ?? 'owner@demo.in',
    'action': action,
    'entity': entity,
    'entity_id': entityId,
    'before': before is Map ? Map<String, dynamic>.from(before) : before,
    'after': after is Map ? Map<String, dynamic>.from(after) : after,
    'ip': '127.0.0.1',
  });
}

void _notify(String kind, String title, String body, [String? link]) {
  _db.insert('notifications', {'user_id': D.e1, 'kind': kind, 'title': title, 'body': body, 'link': link, 'is_read': false});
}

/// Re-derive the joined objects on an employee row.
void _linkEmployee(Row e) {
  e['department'] = _ref(_db.byId('departments', e['department_id']), ['id', 'name']);
  e['designation'] = _ref(_db.byId('designations', e['designation_id']), ['id', 'name']);
  e['role'] = _ref(_db.byId('roles', e['role_id']), ['id', 'name', 'is_super_admin']);
  e['manager'] = _ref(_db.byId('employees', e['reporting_manager_id']), ['id', 'full_name']);
  e['status'] = e['employment_status'];
}

void _linkClient(Row c) {
  c['coordinator'] = _ref(_db.byId('employees', c['coordinator_id']), ['id', 'full_name']);
}

void _linkDesignation(Row d) {
  d['department'] = _ref(_db.byId('departments', d['department_id']), ['id', 'name']);
}

/// After a department / designation / role / employee change, refresh every denormalised join.
void _relinkAll() {
  for (final d in _db.table('designations')) {
    _linkDesignation(d);
  }
  for (final e in _db.table('employees')) {
    _linkEmployee(e);
  }
  for (final c in _db.table('clients')) {
    _linkClient(c);
  }
}

Row _need(String table, String id, String label) => _db.byId(table, id) ?? (throw DemoError('$label not found', 404));

int _nextSeq(String table, String field, String prefix, int start) {
  var max = start - 1;
  for (final r in _db.table(table)) {
    final v = '${r[field]}';
    if (v.startsWith(prefix)) {
      final n = int.tryParse(v.substring(prefix.length));
      if (n != null && n > max) max = n;
    }
  }
  return max + 1;
}

List<Row> _sorted(List<Row> rows, String key) => [...rows]..sort((a, b) => '${a[key]}'.toLowerCase().compareTo('${b[key]}'.toLowerCase()));

String get _meId => D.e1;

/// Effective permission keys for a role (no overrides).
List<String> _rolePerms(String roleId) {
  final role = _db.byId('roles', roleId);
  if (role == null) return [];
  if (role['is_super_admin'] == true) return _allPerms;
  return [
    for (final r in _db.table('role_permissions'))
      if (r['role_id'] == roleId) r['key'] as String,
  ]..sort();
}

// ───────────────────────── seed ─────────────────────────

void seedPeople() {
  _db.seed('modules', [
    for (var i = 0; i < _modules.length; i++) {'id': 'mod-${_modules[i].$1}', 'key': _modules[i].$1, 'name': _modules[i].$2, 'sort_order': i + 1},
  ]);

  Row role(String id, String name, String desc, {bool sup = false}) =>
      {'id': id, 'name': name, 'description': desc, 'is_super_admin': sup, 'is_system': true, 'created_at': _ago(days: 200), 'updated_at': _ago(days: 200)};
  _db.seed('roles', [
    role(D.roleSuper, 'Super Admin', 'Full access to everything', sup: true),
    role(D.roleCoordinator, 'Coordinator', 'Client allocation and workflow coordination'),
    role(D.roleEditor, 'Video Editor', 'Edit assigned videos'),
    role(D.roleCameraman, 'Cameraman', 'Shoots and footage uploads'),
    role(D.roleMeta, 'Meta Marketing', 'Social media and ad campaigns'),
    role(D.roleAccounts, 'Accounts', 'Invoices, payments, expenses and payroll'),
  ]);

  const common = {
    'attendance': ['view'],
    'leave': ['view', 'create'],
    'notifications': ['view'],
    'dashboard': ['view'],
  };
  final sets = <String, Map<String, List<String>>>{
    D.roleCoordinator: {
      ...common,
      'clients': ['view', 'edit', 'assign'],
      'projects': ['view', 'create', 'edit'],
      'videos': ['view', 'create', 'edit', 'assign'],
      'coordinator': ['view', 'create', 'edit', 'assign'],
      'delivery': ['view', 'edit'],
      'cameraman': ['view'],
      'editing': ['view'],
    },
    D.roleEditor: {
      ...common,
      'editing': ['view', 'edit'],
      'videos': ['view', 'edit'],
    },
    D.roleCameraman: {
      ...common,
      'cameraman': ['view', 'create', 'edit'],
      'equipment': ['view'],
    },
    D.roleMeta: {
      ...common,
      'meta': ['view', 'create', 'edit'],
      'clients': ['view'],
    },
    D.roleAccounts: {
      ...common,
      'clients': ['view'],
      'accounts': ['view', 'create', 'edit', 'export'],
      'payroll': ['view', 'create', 'edit', 'approve', 'export'],
      'reports': ['view', 'export'],
      'employee_sensitive': ['view', 'edit'],
      'finance_bank': ['view', 'edit'],
    },
  };
  _db.seed('role_permissions', [
    for (final e in sets.entries)
      for (final m in e.value.entries)
        for (final a in m.value) {'id': 'rp-${e.key}-${m.key}-$a', 'role_id': e.key, 'key': '${m.key}:$a'},
  ]);
  _db.seed('employee_permissions', [
    {'id': 'ep-1', 'employee_id': D.e5, 'key': 'videos:assign', 'granted': true},
  ]);

  Row dep(String id, String name, String desc) => {'id': id, 'name': name, 'description': desc, 'is_active': true, 'created_at': _ago(days: 200), 'updated_at': _ago(days: 200)};
  _db.seed('departments', [
    dep(D.depAdmin, 'Management / Owner', 'Leadership, strategy and agency operations'),
    dep(D.depProduction, 'Production Team', 'Coordinators and cameramen running shoots'),
    dep(D.depEditing, 'Video Editing Team', 'Post-production, edits and revisions'),
    dep(D.depMarketing, 'Meta Marketing Team', 'Social media, ads and growth campaigns'),
    dep(D.depAccounts, 'Accounts Team', 'Invoices, payments and payroll'),
  ]);

  Row des(String id, String dep, String name) => {'id': id, 'department_id': dep, 'name': name, 'is_active': true, 'created_at': _ago(days: 200)};
  _db.seed('designations', [
    des('des-owner', D.depAdmin, 'Owner'),
    des('des-coord', D.depProduction, 'Project Coordinator'),
    des('des-cam', D.depProduction, 'Cameraman'),
    des('des-scam', D.depProduction, 'Senior Cameraman'),
    des('des-edit', D.depEditing, 'Video Editor'),
    des('des-sedit', D.depEditing, 'Senior Editor'),
    des('des-meta', D.depMarketing, 'Meta Marketing Executive'),
    des('des-acc', D.depAccounts, 'Accountant'),
  ]);

  Row emp(String id, int n, String name, String email, String phone, String dep, String des, String roleId, String? mgr, String status, int joinedDaysAgo, String city) => {
        'id': id,
        'user_id': 'user-$id',
        'employee_code': 'EMP-${1000 + n}',
        'full_name': name,
        'profile_photo_path': null,
        'phone': phone,
        'email': email,
        'address': city,
        'date_of_joining': _dayAgo(joinedDaysAgo),
        'department_id': dep,
        'designation_id': des,
        'role_id': roleId,
        'reporting_manager_id': mgr,
        'emergency_contact_name': 'Family contact',
        'emergency_contact_phone': '+91 90000 0${1000 + n}',
        'employment_status': status,
        'created_at': _ago(days: joinedDaysAgo),
        'updated_at': _ago(days: 10),
      };
  final emps = [
    emp(D.e1, 1, 'Aarav Mehta', 'aarav.mehta@pixelcraft.in', '+91 98200 11001', D.depAdmin, 'des-owner', D.roleSuper, null, 'active', 900, 'Bandra West, Mumbai, Maharashtra'),
    emp(D.e2, 2, 'Priya Nair', 'priya.nair@pixelcraft.in', '+91 98450 22002', D.depProduction, 'des-coord', D.roleCoordinator, D.e1, 'active', 700, 'Indiranagar, Bengaluru, Karnataka'),
    emp(D.e3, 3, 'Rohan Kapoor', 'rohan.kapoor@pixelcraft.in', '+91 98110 33003', D.depProduction, 'des-scam', D.roleCameraman, D.e2, 'active', 640, 'Rajouri Garden, New Delhi'),
    emp(D.e4, 4, 'Sneha Iyer', 'sneha.iyer@pixelcraft.in', '+91 98840 44004', D.depEditing, 'des-sedit', D.roleEditor, D.e2, 'active', 520, 'Adyar, Chennai, Tamil Nadu'),
    emp(D.e5, 5, 'Karthik Reddy', 'karthik.reddy@pixelcraft.in', '+91 99890 55005', D.depEditing, 'des-edit', D.roleEditor, D.e2, 'active', 310, 'Madhapur, Hyderabad, Telangana'),
    emp(D.e6, 6, 'Ananya Sharma', 'ananya.sharma@pixelcraft.in', '+91 98765 66006', D.depMarketing, 'des-meta', D.roleMeta, D.e2, 'active', 260, 'Koregaon Park, Pune, Maharashtra'),
    emp(D.e7, 7, 'Vikram Singh', 'vikram.singh@pixelcraft.in', '+91 97170 77007', D.depAccounts, 'des-acc', D.roleAccounts, D.e1, 'active', 450, 'Sector 62, Noida, Uttar Pradesh'),
    emp(D.e8, 8, 'Imran Sheikh', 'imran.sheikh@pixelcraft.in', '+91 98330 88008', D.depProduction, 'des-cam', D.roleCameraman, D.e2, 'probation', 45, 'Andheri East, Mumbai, Maharashtra'),
  ];
  for (final e in emps) {
    _linkEmployee(e);
  }
  _db.seed('employees', emps);
  for (final d in _db.table('designations')) {
    _linkDesignation(d);
  }

  const salaries = {D.e1: 150000, D.e2: 55000, D.e3: 48000, D.e4: 52000, D.e5: 38000, D.e6: 42000, D.e7: 45000, D.e8: 28000};
  _db.seed('employee_salary', [
    for (final e in salaries.entries) {'id': 'sal-${e.key}', 'employee_id': e.key, 'basic_salary': e.value, 'effective_from': _dayAgo(200), 'notes': null, 'created_at': _ago(days: 200)},
  ]);
  const banks = [
    (D.e1, 'HDFC Bank', 'Aarav Mehta', '4821', 'HDFC0000123', 'Bandra West'),
    (D.e2, 'ICICI Bank', 'Priya Nair', '7733', 'ICIC0001245', 'Indiranagar'),
    (D.e3, 'State Bank of India', 'Rohan Kapoor', '5510', 'SBIN0004521', 'Rajouri Garden'),
    (D.e4, 'Axis Bank', 'Sneha Iyer', '9024', 'UTIB0000987', 'Adyar'),
    (D.e7, 'Kotak Mahindra Bank', 'Vikram Singh', '3318', 'KKBK0000650', 'Noida Sector 62'),
  ];
  _db.seed('employee_bank_details', [
    for (final b in banks) {'id': 'bank-${b.$1}', 'employee_id': b.$1, 'bank_name': b.$2, 'account_holder': b.$3, 'account_last4': b.$4, 'ifsc_code': b.$5, 'branch': b.$6, 'updated_at': _ago(days: 30)},
  ]);

  Row cli(String id, int n, String name, String contact, String phone, String email, String ig, String category, int startAgo, int endAhead, String coord, num pkg, int vpm, int due, num collected, String status, int createdAgo,
          [String? notes]) =>
      {
        'id': id,
        'client_code': 'CLI-${1000 + n}',
        'business_name': name,
        'contact_person': contact,
        'phone': phone,
        'whatsapp': phone,
        'email': email,
        'instagram': ig,
        'facebook': null,
        'business_category': category,
        'project_start_date': _dayAgo(startAgo),
        'project_end_date': _dayAhead(endAhead),
        'coordinator_id': coord,
        'monthly_package_amount': pkg,
        'payment_frequency': 'monthly',
        'videos_per_month': vpm,
        'videos_per_week': (vpm / 4).ceil(),
        'payment_due_day': due,
        'collected_amount': collected,
        'pending_amount': (pkg - collected).clamp(0, double.infinity),
        'status': status,
        'notes': notes,
        'created_by': 'user-${D.e1}',
        'created_at': _ago(days: createdAgo),
        'updated_at': _ago(days: 2),
      };
  final clients = [
    cli(D.c5, 5, 'Swarna Mahal Jewellers', 'Meenakshi Agarwal', '+91 98290 55505', 'meenakshi@swarnamahal.in', '@swarnamahal', 'Jewellery', 0, 180, D.e2, 60000, 10, 1, 0, 'lead', 2, 'Festive season campaign discussion in progress.'),
    cli(D.c4, 4, 'UrbanNest Realty', 'Harsh Vardhan', '+91 99100 44404', 'harsh@urbannest.in', '@urbannest.realty', 'Real Estate', 120, 60, D.e2, 75000, 12, 10, 75000, 'active', 120, 'Walkthrough videos for new launches.'),
    cli(D.c3, 3, 'FitNation Gym', 'Deepak Chauhan', '+91 98180 33303', 'deepak@fitnation.in', '@fitnation.gym', 'Fitness', 200, 30, D.e2, 38000, 8, 7, 19000, 'active', 200),
    cli(D.c2, 2, 'Glow Studio Salon & Spa', 'Nisha Verma', '+91 98730 22202', 'nisha@glowstudio.in', '@glowstudio.salon', 'Beauty & Wellness', 260, 90, D.e2, 32000, 10, 5, 32000, 'active', 260),
    cli(D.c1, 1, 'Spice Route Kitchen', 'Rajiv Menon', '+91 98450 11101', 'rajiv@spiceroute.in', '@spiceroutekitchen', 'Restaurant', 400, 120, D.e2, 45000, 12, 5, 30000, 'paused', 400, 'Paused for kitchen renovation; resumes next month.'),
  ];
  for (final c in clients) {
    _linkClient(c);
  }
  _db.seed('clients', clients);

  _db.seed('client_attachments', [
    {'id': 'att-1', 'client_id': D.c1, 'file_name': 'Service-Agreement-2026.pdf', 'storage_path': '${D.c1}/service-agreement.pdf', 'created_at': _ago(days: 90)},
    {'id': 'att-2', 'client_id': D.c1, 'file_name': 'Brand-Guidelines.pdf', 'storage_path': '${D.c1}/brand-guidelines.pdf', 'created_at': _ago(days: 60)},
    {'id': 'att-3', 'client_id': D.c2, 'file_name': 'Contract-Glow-Studio.pdf', 'storage_path': '${D.c2}/contract.pdf', 'created_at': _ago(days: 40)},
  ]);

  var ai = 0;
  Row asg(String client, String emp, String team) => {'id': 'asg-${ai++}', 'client_id': client, 'employee_id': emp, 'team': team, 'assigned_at': _ago(days: 60)};
  _db.seed('client_team_assignments', [
    for (final c in D.clients) asg(c, D.e2, 'coordinator'),
    asg(D.c1, D.e4, 'editing'), asg(D.c1, D.e3, 'cameraman'), asg(D.c1, D.e6, 'meta'),
    asg(D.c2, D.e5, 'editing'), asg(D.c2, D.e3, 'cameraman'), asg(D.c2, D.e6, 'meta'),
    asg(D.c3, D.e4, 'editing'), asg(D.c3, D.e8, 'cameraman'),
    asg(D.c4, D.e5, 'editing'), asg(D.c4, D.e3, 'cameraman'), asg(D.c4, D.e8, 'cameraman'), asg(D.c4, D.e6, 'meta'),
    asg(D.c5, D.e4, 'editing'),
  ]);

  _db.seed('app_settings', [
    {
      'id': 'attendance',
      'key': 'attendance',
      'value': _defaultAttendance(),
    },
    {'id': 'leave', 'key': 'leave', 'value': _defaultLeave()},
  ]);

  Row n(String kind, String title, String body, String link, int mins, {bool read = false}) =>
      {'id': 'ntf-$mins', 'user_id': D.e1, 'kind': kind, 'title': title, 'body': body, 'link': link, 'is_read': read, 'created_at': _ago(minutes: mins)};
  _db.seed('notifications', [
    n('leave_request', 'New leave request', 'Sneha Iyer requested casual leave for ${_dayAhead(3)}.', '/leave', 25),
    n('video', 'Video ready for client review', 'Diwali Offer Reel for Glow Studio moved to client review.', '/videos', 95),
    n('revision', 'Changes requested', 'FitNation Gym asked for edits on "Transformation Story".', '/videos', 240),
    n('equipment', 'Equipment return overdue', 'Sony FX3 issued to Rohan Kapoor was due back yesterday.', '/equipment', 60 * 20),
    n('payroll', 'Payslips generated', 'Payslips for last month are pending payment.', '/payroll', 60 * 30, read: true),
    n('general', 'Welcome to the demo', 'Everything you see here is sample data and resets on reload.', '/dashboard', 60 * 50, read: true),
    n('leave_decision', 'Leave approved', 'Ananya Sharma\'s leave request was approved.', '/leave', 60 * 72, read: true),
    n('video', 'Video delivered', 'UrbanNest "Sky Villa Walkthrough" was delivered to the client.', '/videos', 60 * 96, read: true),
  ]);

  Row log(String action, String entity, String id, int minsAgo, {Object? before, Object? after}) => {
        'id': 'aud-$minsAgo',
        'actor_id': D.e1,
        'actor_email': 'aarav.mehta@pixelcraft.in',
        'action': action,
        'entity': entity,
        'entity_id': id,
        'before': before,
        'after': after,
        'ip': '103.21.58.14',
        'created_at': _ago(minutes: minsAgo),
      };
  _db.seed('audit_logs', [
    log('update', 'client', D.c4, 40, before: {'status': 'lead'}, after: {'status': 'active'}),
    log('create', 'employee', D.e8, 60 * 24 * 45, after: {'full_name': 'Imran Sheikh', 'employment_status': 'probation'}),
    log('set_assignments', 'client', D.c4, 60 * 5, after: {'assignments': 4}),
    log('view_sensitive', 'employee', D.e3, 60 * 8),
    log('update_sensitive', 'employee', D.e4, 60 * 26, after: {'basic_salary': 52000, 'bank_name': 'Axis Bank'}),
    log('set_permissions', 'role', D.roleAccounts, 60 * 30, before: {'count': 18}, after: {'permissions': ['accounts:view', 'accounts:create']}),
    log('update', 'settings', 'attendance', 60 * 50, before: {'late_grace_minutes': 0}, after: {'late_grace_minutes': 10}),
    log('create', 'client', D.c5, 60 * 48, after: {'business_name': 'Swarna Mahal Jewellers', 'status': 'lead'}),
    log('update', 'department', D.depMarketing, 60 * 24 * 4, before: {'description': 'Social media'}, after: {'description': 'Social media, ads and growth campaigns'}),
    log('deactivate', 'employee', D.e8, 60 * 24 * 6, before: {'status': 'probation'}, after: {'status': 'inactive'}),
    log('reactivate', 'employee', D.e8, 60 * 24 * 6 - 30, before: {'status': 'inactive'}, after: {'status': 'probation'}),
    log('add_attachment', 'client', D.c1, 60 * 24 * 9, after: {'file': 'Brand-Guidelines.pdf'}),
    log('update', 'client', D.c1, 60 * 24 * 12, before: {'status': 'active'}, after: {'status': 'paused'}),
    log('set_overrides', 'employee', D.e5, 60 * 24 * 15, after: {'overrides': [{'key': 'videos:assign', 'granted': true}]}),
  ]);
}

Map<String, dynamic> _defaultAttendance() => {
      'standard_minutes': 490,
      'overtime_enabled': true,
      'overtime_rate_per_hour': 30,
      'overtime_rounding_minutes': 1,
      'overtime_rounding_mode': 'floor',
      'overtime_min_minutes': 0,
      'overtime_excluded_department_ids': <String>[],
      'work_start_time': '09:00',
      'late_grace_minutes': 10,
      'utc_offset_minutes': 330,
    };

Map<String, dynamic> _defaultLeave() => {
      'casual_leave_days_per_request': 1,
      'monthly_permission_hours': 3,
      'permission_hours_per_request': 1,
      'permission_excess_deduction': {'mode': 'half_day', 'fixed_amount': 0},
      'working_days_per_month': 30,
    };

Map<String, dynamic> _settings(String key) {
  final defaults = key == 'attendance' ? _defaultAttendance() : _defaultLeave();
  final stored = _db.byId('app_settings', key)?['value'];
  final merged = {...defaults, if (stored is Map) ...Map<String, dynamic>.from(stored)};
  if (key == 'leave') {
    final d = merged['permission_excess_deduction'];
    merged['permission_excess_deduction'] = {
      ...(defaults['permission_excess_deduction'] as Map),
      if (d is Map) ...Map<String, dynamic>.from(d),
    };
  }
  return merged;
}

// ───────────────────────── routes ─────────────────────────

List<DemoRoute> peopleRoutes() => [
      ..._authRoutes(),
      ..._accessRoutes(),
      ..._orgRoutes(),
      ..._employeeRoutes(),
      ..._clientRoutes(),
      ..._settingsRoutes(),
      ..._platformRoutes(),
    ];

List<DemoRoute> _authRoutes() => [
      DemoRoute('GET', r'/auth/me', (r) => {'employee': _db.byId('employees', _meId), 'superAdmin': true, 'permissions': _allPerms}),
      DemoRoute('PATCH', r'/auth/me', (r) {
        const allowed = ['phone', 'address', 'emergency_contact_name', 'emergency_contact_phone'];
        final body = r.json;
        final bad = body.keys.where((k) => !allowed.contains(k)).toList();
        if (bad.isNotEmpty) throw DemoError("Unrecognized key(s) in object: ${bad.map((k) => "'$k'").join(', ')}");
        final before = Map<String, dynamic>.from(_need('employees', _meId, 'Employee'));
        final row = _db.update('employees', _meId, {for (final k in body.keys) k: _s(body[k])});
        _audit('update_self', 'employee', _meId, before: {for (final k in body.keys) k: before[k]}, after: body);
        return row;
      }),
    ];

List<DemoRoute> _accessRoutes() => [
      DemoRoute('GET', r'/access/modules', (r) => {'actions': _actions, 'modules': _db.table('modules')}),
      DemoRoute('GET', r'/access/roles', (r) => _sorted(_db.table('roles'), 'name')),
      DemoRoute('POST', r'/access/roles', (r) {
        final b = _roleBody(r.json);
        if (_db.table('roles').any((x) => '${x['name']}'.toLowerCase() == '${b['name']}'.toLowerCase())) {
          throw DemoError('duplicate key value violates unique constraint "roles_name_key"', 409);
        }
        final row = _db.insert('roles', {...b, 'is_super_admin': false, 'is_system': false});
        _audit('create', 'role', row['id'] as String, after: row);
        return row;
      }),
      DemoRoute('PUT', r'/access/roles/([^/]+)', (r) {
        final before = Map<String, dynamic>.from(_need('roles', r.g(1), 'Role'));
        if (before['is_super_admin'] == true) throw DemoError('The Super Admin role cannot be modified');
        final b = _roleBody(r.json);
        if (_db.table('roles').any((x) => x['id'] != r.g(1) && '${x['name']}'.toLowerCase() == '${b['name']}'.toLowerCase())) {
          throw DemoError('duplicate key value violates unique constraint "roles_name_key"', 409);
        }
        final row = _db.update('roles', r.g(1), b);
        _relinkAll();
        _audit('update', 'role', row['id'] as String, before: before, after: row);
        return row;
      }),
      DemoRoute('DELETE', r'/access/roles/([^/]+)', (r) {
        final before = Map<String, dynamic>.from(_need('roles', r.g(1), 'Role'));
        if (before['is_system'] == true) throw DemoError('System roles cannot be deleted');
        final n = _db.table('employees').where((e) => e['role_id'] == r.g(1)).length;
        if (n > 0) throw DemoError('$n employee(s) still use this role', 409);
        _db.remove('roles', r.g(1));
        _db.table('role_permissions').removeWhere((x) => x['role_id'] == r.g(1));
        _audit('delete', 'role', r.g(1), before: before);
        return null;
      }),
      DemoRoute('GET', r'/access/roles/([^/]+)/permissions', (r) {
        _need('roles', r.g(1), 'Role');
        return {'permissions': _rolePerms(r.g(1))};
      }),
      DemoRoute('PUT', r'/access/roles/([^/]+)/permissions', (r) {
        final role = _need('roles', r.g(1), 'Role');
        if (role['is_super_admin'] == true) throw DemoError('The Super Admin role always has full access');
        final raw = r.json['permissions'];
        if (raw is! List) throw DemoError('permissions: Required');
        final keys = raw.map((e) => '$e').toList();
        final known = _allPerms.toSet();
        final unknown = keys.where((k) => !_keyRe.hasMatch(k) || !known.contains(k)).toList();
        if (unknown.isNotEmpty) throw DemoError('Unknown permission(s): ${unknown.join(', ')}');
        final before = _db.table('role_permissions').where((x) => x['role_id'] == r.g(1)).length;
        _db.table('role_permissions').removeWhere((x) => x['role_id'] == r.g(1));
        for (final k in keys.toSet()) {
          _db.table('role_permissions').add({'id': _db.newId(), 'role_id': r.g(1), 'key': k});
        }
        final out = keys.toSet().toList()..sort();
        _audit('set_permissions', 'role', r.g(1), before: {'count': before}, after: {'permissions': out});
        return {'permissions': out};
      }),
      DemoRoute('GET', r'/access/employees/([^/]+)(?:/permissions)?', (r) => {
            'overrides': [
              for (final o in _db.table('employee_permissions'))
                if (o['employee_id'] == r.g(1)) {'key': o['key'], 'granted': o['granted']},
            ],
          }),
      DemoRoute('PUT', r'/access/employees/([^/]+)(?:/permissions)?', (r) {
        final raw = r.json['overrides'];
        if (raw is! List) throw DemoError('overrides: Required');
        final known = _allPerms.toSet();
        final list = <Map<String, dynamic>>[];
        for (final o in raw) {
          final m = o is Map ? o : const {};
          final key = '${m['key']}';
          if (!known.contains(key)) throw DemoError('Unknown permission in overrides');
          list.add({'key': key, 'granted': m['granted'] == true});
        }
        _need('employees', r.g(1), 'Employee');
        _db.table('employee_permissions').removeWhere((x) => x['employee_id'] == r.g(1));
        for (final o in list) {
          _db.table('employee_permissions').add({'id': _db.newId(), 'employee_id': r.g(1), ...o});
        }
        _audit('set_overrides', 'employee', r.g(1), after: {'overrides': list});
        return {'overrides': list};
      }),
    ];

Row _roleBody(Row body) {
  final name = _s(body['name']);
  if (name == null || name.length < 2) throw DemoError('name: String must contain at least 2 character(s)');
  if (name.length > 60) throw DemoError('name: String must contain at most 60 character(s)');
  return {'name': name, 'description': _s(body['description'])};
}

List<DemoRoute> _orgRoutes() => [
      DemoRoute('GET', r'/org/departments', (r) => _db.paged(r, _sorted(_db.table('departments'), 'name'), filters: ['is_active'])),
      DemoRoute('GET', r'/org/departments/([^/]+)', (r) => _need('departments', r.g(1), 'department')),
      DemoRoute('POST', r'/org/departments', (r) {
        final b = _deptBody(r.json);
        _assertUniqueDept(b['name'] as String, null);
        final row = _db.insert('departments', {'is_active': true, ...b});
        _audit('create', 'department', row['id'] as String, after: row);
        return row;
      }),
      DemoRoute('PUT', r'/org/departments/([^/]+)', (r) {
        final before = Map<String, dynamic>.from(_need('departments', r.g(1), 'department'));
        final b = _deptBody(r.json);
        _assertUniqueDept(b['name'] as String, r.g(1));
        final row = _db.update('departments', r.g(1), b);
        _relinkAll();
        _audit('update', 'department', r.g(1), before: before, after: row);
        return row;
      }),
      DemoRoute('DELETE', r'/org/departments/([^/]+)', (r) {
        final before = Map<String, dynamic>.from(_need('departments', r.g(1), 'department'));
        _db.remove('departments', r.g(1));
        for (final e in _db.table('employees')) {
          if (e['department_id'] == r.g(1)) e['department_id'] = null;
        }
        for (final d in _db.table('designations')) {
          if (d['department_id'] == r.g(1)) d['department_id'] = null;
        }
        _relinkAll();
        _audit('delete', 'department', r.g(1), before: before);
        return null;
      }),
      DemoRoute('GET', r'/org/designations', (r) => _db.paged(r, _sorted(_db.table('designations'), 'name'), filters: ['department_id', 'is_active'])),
      DemoRoute('GET', r'/org/designations/([^/]+)', (r) => _need('designations', r.g(1), 'designation')),
      DemoRoute('POST', r'/org/designations', (r) {
        final b = _desigBody(r.json);
        final row = _db.insert('designations', {'is_active': true, ...b});
        _linkDesignation(row);
        _audit('create', 'designation', row['id'] as String, after: row);
        return row;
      }),
      DemoRoute('PUT', r'/org/designations/([^/]+)', (r) {
        final before = Map<String, dynamic>.from(_need('designations', r.g(1), 'designation'));
        final row = _db.update('designations', r.g(1), _desigBody(r.json));
        _relinkAll();
        _audit('update', 'designation', r.g(1), before: before, after: row);
        return row;
      }),
      DemoRoute('DELETE', r'/org/designations/([^/]+)', (r) {
        final before = Map<String, dynamic>.from(_need('designations', r.g(1), 'designation'));
        _db.remove('designations', r.g(1));
        for (final e in _db.table('employees')) {
          if (e['designation_id'] == r.g(1)) e['designation_id'] = null;
        }
        _relinkAll();
        _audit('delete', 'designation', r.g(1), before: before);
        return null;
      }),
    ];

Row _deptBody(Row body) {
  final name = _s(body['name']);
  if (name == null || name.length < 2) throw DemoError('name: String must contain at least 2 character(s)');
  return {
    'name': name,
    'description': _s(body['description']),
    if (body['is_active'] is bool) 'is_active': body['is_active'],
  };
}

void _assertUniqueDept(String name, String? exceptId) {
  if (_db.table('departments').any((d) => d['id'] != exceptId && '${d['name']}'.toLowerCase() == name.toLowerCase())) {
    throw DemoError('duplicate key value violates unique constraint "departments_name_key"', 409);
  }
}

Row _desigBody(Row body) {
  final name = _s(body['name']);
  if (name == null || name.length < 2) throw DemoError('name: String must contain at least 2 character(s)');
  final dep = _s(body['department_id']);
  return {
    'name': name,
    'department_id': dep,
    if (body['is_active'] is bool) 'is_active': body['is_active'],
  };
}

// ───────────────────────── employees ─────────────────────────

const _empStatuses = ['active', 'on_leave', 'probation', 'resigned', 'terminated', 'inactive'];
const _empFields = [
  'full_name',
  'phone',
  'address',
  'date_of_joining',
  'department_id',
  'designation_id',
  'role_id',
  'reporting_manager_id',
  'emergency_contact_name',
  'emergency_contact_phone',
  'employment_status',
];

Row _empPatch(Row body, {required bool create}) {
  final out = <String, dynamic>{};
  for (final k in _empFields) {
    if (!body.containsKey(k)) continue;
    final v = body[k];
    out[k] = v is String ? _s(v) : v;
  }
  if (create || out.containsKey('full_name')) {
    final n = out['full_name'] as String?;
    if (n == null || n.length < 2) throw DemoError('full_name: String must contain at least 2 character(s)');
  }
  if (create && out['role_id'] == null) throw DemoError('role_id: Required');
  if (out.containsKey('role_id') && out['role_id'] == null) throw DemoError('role_id: Expected string, received null');
  if (out['role_id'] != null) _need('roles', out['role_id'] as String, 'Role');
  final st = out['employment_status'];
  if (st != null && !_empStatuses.contains(st)) throw DemoError('employment_status: Invalid enum value');
  final doj = out['date_of_joining'];
  if (doj != null && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch('$doj')) throw DemoError('date_of_joining: Invalid date');
  return out;
}

List<DemoRoute> _employeeRoutes() => [
      DemoRoute('GET', r'/employees', (r) => _db.paged(r, _sorted(_db.table('employees'), 'full_name'),
          searchIn: ['full_name', 'email', 'employee_code', 'phone'], filters: ['department_id', 'role_id', 'employment_status'])),
      DemoRoute('GET', r'/employees/([^/]+)', (r) => _need('employees', r.g(1), 'Employee')),
      DemoRoute('POST', r'/employees', (r) {
        final body = r.json;
        final email = (_s(body['email']) ?? '').toLowerCase();
        if (!_emailRe.hasMatch(email)) throw DemoError('email: Invalid email');
        final patch = _empPatch(body, create: true);
        if (_db.table('employees').any((e) => '${e['email']}'.toLowerCase() == email)) {
          throw DemoError('An account with this email already exists', 409);
        }
        final code = 'EMP-${_nextSeq('employees', 'employee_code', 'EMP-', 1001)}';
        final row = _db.insert('employees', {
          'employee_code': code,
          'profile_photo_path': null,
          'employment_status': 'active',
          ...patch,
          'email': email,
          'user_id': 'user-${_db.newId()}',
        });
        _linkEmployee(row);
        _audit('create', 'employee', row['id'] as String, after: row);
        _notify('general', 'New employee added', '${row['full_name']} (${row['employee_code']}) joined as ${(row['role'] as Map?)?['name'] ?? 'employee'}.', '/employees/${row['id']}');
        return row;
      }),
      DemoRoute('PUT', r'/employees/([^/]+)', (r) {
        final before = Map<String, dynamic>.from(_need('employees', r.g(1), 'Employee'));
        final patch = _empPatch(r.json, create: false);
        if (patch['reporting_manager_id'] == r.g(1)) throw DemoError('An employee cannot report to themselves');
        final row = _db.update('employees', r.g(1), patch);
        _linkEmployee(row);
        _relinkAll();
        _audit('update', 'employee', r.g(1), before: before, after: row);
        return row;
      }),
      DemoRoute('POST', r'/employees/([^/]+)/(deactivate|reactivate)', (r) {
        final active = r.g(2) == 'reactivate';
        if (r.g(1) == _meId) throw DemoError('You cannot deactivate your own account');
        final emp = _need('employees', r.g(1), 'Employee');
        final prev = emp['employment_status'];
        final status = active ? 'active' : 'inactive';
        _db.update('employees', emp['id'], {'employment_status': status});
        _linkEmployee(emp);
        _audit(active ? 'reactivate' : 'deactivate', 'employee', emp['id'] as String, before: {'status': prev}, after: {'status': status});
        return {'id': emp['id'], 'employment_status': status};
      }),
      DemoRoute('POST', r'/employees/([^/]+)/reset-password', (r) {
        final emp = _need('employees', r.g(1), 'Employee');
        final pw = _s(r.json['password']) ?? '';
        if (pw.length < 8) throw DemoError('password: Password must be at least 8 characters');
        _audit('reset_password', 'employee', emp['id'] as String);
        return {'ok': true};
      }),
      DemoRoute('POST', r'/employees/([^/]+)/photo', (r) {
        _need('employees', r.g(1), 'Employee');
        final name = _s(r.json['file_name']) ?? 'photo.jpg';
        final path = '${r.g(1)}/${DateTime.now().millisecondsSinceEpoch}-$name';
        _db.update('employees', r.g(1), {'profile_photo_path': path});
        _audit('update_photo', 'employee', r.g(1));
        return {'path': path};
      }),
      DemoRoute('GET', r'/employees/([^/]+)/photo-url', (r) {
        _need('employees', r.g(1), 'Employee');
        return {'url': null};
      }),
      DemoRoute('GET', r'/employees/([^/]+)/sensitive', (r) {
        Row? sal;
        for (final s in _db.table('employee_salary')) {
          if (s['employee_id'] == r.g(1) && (sal == null || '${s['effective_from']}'.compareTo('${sal['effective_from']}') >= 0)) sal = s;
        }
        final bank = _db.table('employee_bank_details').where((b) => b['employee_id'] == r.g(1)).firstOrNull;
        _audit('view_sensitive', 'employee', r.g(1));
        return {
          'basic_salary': sal?['basic_salary'],
          'bank': bank == null
              ? null
              : {
                  'bank_name': bank['bank_name'],
                  'account_holder': bank['account_holder'],
                  'account_last4': bank['account_last4'],
                  'ifsc_code': bank['ifsc_code'],
                  'branch': bank['branch'],
                  'account_number_masked': bank['account_last4'] == null ? null : '••••${bank['account_last4']}',
                },
        };
      }),
      DemoRoute('PUT', r'/employees/([^/]+)/sensitive', (r) {
        final b = r.json;
        const allowed = ['basic_salary', 'bank_name', 'account_holder', 'account_number', 'ifsc_code', 'branch'];
        final bad = b.keys.where((k) => !allowed.contains(k)).toList();
        if (bad.isNotEmpty) throw DemoError("Unrecognized key(s) in object: ${bad.map((k) => "'$k'").join(', ')}");
        if (b['basic_salary'] != null) {
          final v = b['basic_salary'];
          if (v is! num) throw DemoError('basic_salary: Expected number');
          if (v < 0 || v > 100000000) throw DemoError('basic_salary: Number out of range');
        }
        final acc = b['account_number'] == null ? null : '${b['account_number']}'.trim();
        if (acc != null && !RegExp(r'^\d{6,20}$').hasMatch(acc)) throw DemoError('Account number must be 6–20 digits');
        final ifsc = _s(b['ifsc_code'])?.toUpperCase();
        if (ifsc != null && !RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$').hasMatch(ifsc)) throw DemoError('Invalid IFSC code');
        _need('employees', r.g(1), 'Employee');
        if (b['basic_salary'] != null) {
          _db.insert('employee_salary', {'employee_id': r.g(1), 'basic_salary': b['basic_salary'], 'effective_from': _ymd(DateTime.now()), 'notes': null, 'created_by': 'user-$_meId'});
        }
        final bankPatch = <String, dynamic>{
          if (b.containsKey('bank_name')) 'bank_name': _s(b['bank_name']),
          if (b.containsKey('account_holder')) 'account_holder': _s(b['account_holder']),
          if (b.containsKey('ifsc_code')) 'ifsc_code': ifsc,
          if (b.containsKey('branch')) 'branch': _s(b['branch']),
          if (acc != null) 'account_last4': acc.substring(acc.length - 4),
        };
        if (bankPatch.isNotEmpty) {
          final existing = _db.table('employee_bank_details').where((x) => x['employee_id'] == r.g(1)).firstOrNull;
          if (existing != null) {
            _db.update('employee_bank_details', existing['id'], bankPatch);
          } else {
            _db.insert('employee_bank_details', {'employee_id': r.g(1), ...bankPatch});
          }
        }
        _audit('update_sensitive', 'employee', r.g(1), after: {
          if (b['basic_salary'] != null) 'basic_salary': '[redacted]',
          ...{for (final k in bankPatch.keys.where((k) => k != 'account_last4')) k: '[redacted]'},
          if (acc != null) 'account_number': '[redacted]',
        });
        return {'ok': true};
      }),
    ];

// ───────────────────────── clients ─────────────────────────

const _clientStatuses = ['lead', 'active', 'paused', 'completed', 'cancelled'];
const _clientFields = [
  'business_name',
  'contact_person',
  'phone',
  'whatsapp',
  'email',
  'instagram',
  'facebook',
  'business_category',
  'project_start_date',
  'project_end_date',
  'coordinator_id',
  'monthly_package_amount',
  'payment_frequency',
  'videos_per_month',
  'videos_per_week',
  'payment_due_day',
  'collected_amount',
  'status',
  'notes',
];

Row _clientPatch(Row body, {required bool create, Row? existing}) {
  final out = <String, dynamic>{};
  for (final k in _clientFields) {
    if (!body.containsKey(k)) continue;
    final v = body[k];
    out[k] = v is String ? _s(v) : v;
  }
  if (create || out.containsKey('business_name')) {
    final n = out['business_name'] as String?;
    if (n == null || n.length < 2) throw DemoError('business_name: String must contain at least 2 character(s)');
  }
  final email = out['email'] as String?;
  if (email != null && !_emailRe.hasMatch(email)) throw DemoError('email: Invalid email');
  if (out.containsKey('status') && !_clientStatuses.contains(out['status'])) throw DemoError('status: Invalid enum value');
  if (out.containsKey('payment_frequency') && !const ['monthly', 'weekly', 'custom'].contains(out['payment_frequency'])) {
    throw DemoError('payment_frequency: Invalid enum value');
  }
  for (final k in ['monthly_package_amount', 'collected_amount']) {
    if (out.containsKey(k) && out[k] != null) {
      final v = out[k];
      if (v is! num) throw DemoError('$k: Expected number');
      if (v < 0) throw DemoError('$k: Number must be greater than or equal to 0');
    }
  }
  final start = (out['project_start_date'] ?? existing?['project_start_date']) as String?;
  final end = (out['project_end_date'] ?? existing?['project_end_date']) as String?;
  if (start != null && end != null && end.compareTo(start) < 0) throw DemoError('project_end_date: End date must be on or after start date');
  final pkg = out['monthly_package_amount'] ?? existing?['monthly_package_amount'];
  final col = out['collected_amount'] ?? existing?['collected_amount'];
  if (pkg != null && col != null) {
    final p = _num(pkg) - _num(col);
    out['pending_amount'] = p < 0 ? 0 : p;
  }
  return out;
}

Row _needClient(String id) => _need('clients', id, 'Client');

List<DemoRoute> _clientRoutes() => [
      DemoRoute('GET', r'/clients', (r) => _db.paged(r, _db.table('clients'),
          searchIn: ['business_name', 'contact_person', 'client_code', 'phone'], filters: ['status', 'coordinator_id', 'payment_frequency', 'business_category'])),
      DemoRoute('GET', r'/clients/([^/]+)', (r) => _needClient(r.g(1))),
      DemoRoute('POST', r'/clients', (r) {
        final patch = _clientPatch(r.json, create: true);
        final row = _db.insert('clients', {
          'client_code': 'CLI-${_nextSeq('clients', 'client_code', 'CLI-', 1001)}',
          'monthly_package_amount': 0,
          'collected_amount': 0,
          'pending_amount': 0,
          'payment_frequency': 'monthly',
          'videos_per_month': 0,
          'videos_per_week': 0,
          'status': 'active',
          'created_by': 'user-$_meId',
          ...patch,
        });
        _linkClient(row);
        final coord = row['coordinator_id'];
        if (coord != null) {
          _db.insert('client_team_assignments', {'client_id': row['id'], 'employee_id': coord, 'team': 'coordinator', 'assigned_at': _db.now()});
        }
        _audit('create', 'client', row['id'] as String, after: row);
        _notify('general', 'New client onboarded', '${row['business_name']} (${row['client_code']}) was added.', '/clients/${row['id']}');
        return row;
      }),
      DemoRoute('PUT', r'/clients/([^/]+)', (r) {
        final cur = _needClient(r.g(1));
        final before = Map<String, dynamic>.from(cur);
        final row = _db.update('clients', r.g(1), _clientPatch(r.json, create: false, existing: cur));
        _linkClient(row);
        _audit('update', 'client', r.g(1), before: before, after: row);
        return row;
      }),
      DemoRoute('DELETE', r'/clients/([^/]+)', (r) {
        final before = Map<String, dynamic>.from(_needClient(r.g(1)));
        _db.remove('clients', r.g(1));
        for (final t in ['client_attachments', 'client_team_assignments', 'client_projects', 'videos']) {
          _db.table(t).removeWhere((x) => x['client_id'] == r.g(1));
        }
        _audit('delete', 'client', r.g(1), before: before);
        return null;
      }),
      DemoRoute('GET', r'/clients/([^/]+)/assignments', (r) {
        final rows = _db.table('client_team_assignments').where((a) => a['client_id'] == r.g(1)).toList()
          ..sort((a, b) => '${a['team']}'.compareTo('${b['team']}'));
        return [
          for (final a in rows)
            {
              'id': a['id'],
              'team': a['team'],
              'assigned_at': a['assigned_at'],
              'employee': () {
                final e = _db.byId('employees', a['employee_id']);
                return e == null
                    ? {'id': a['employee_id'], 'full_name': 'Unknown', 'employee_code': '', 'department': null}
                    : {'id': e['id'], 'full_name': e['full_name'], 'employee_code': e['employee_code'], 'department': _ref(_db.byId('departments', e['department_id']), ['name'])};
              }(),
            },
        ];
      }),
      DemoRoute('PUT', r'/clients/([^/]+)/assignments', (r) {
        _needClient(r.g(1));
        final raw = r.json['assignments'];
        if (raw is! List) throw DemoError('assignments: Required');
        if (raw.length > 200) throw DemoError('assignments: Array must contain at most 200 element(s)');
        const teams = ['coordinator', 'editing', 'cameraman', 'meta'];
        final seen = <String>{};
        final rows = <Row>[];
        for (final a in raw) {
          final m = a is Map ? a : const {};
          final emp = '${m['employee_id']}';
          final team = '${m['team']}';
          if (!teams.contains(team)) throw DemoError('assignments.team: Invalid enum value');
          if (_db.byId('employees', emp) == null) throw DemoError('Employee not found', 404);
          if (seen.add('$emp:$team')) rows.add({'id': _db.newId(), 'client_id': r.g(1), 'employee_id': emp, 'team': team, 'assigned_at': _db.now()});
        }
        _db.table('client_team_assignments').removeWhere((a) => a['client_id'] == r.g(1));
        _db.table('client_team_assignments').addAll(rows);
        final coord = rows.where((a) => a['team'] == 'coordinator').firstOrNull;
        final c = _db.update('clients', r.g(1), {'coordinator_id': coord?['employee_id']});
        _linkClient(c);
        _audit('set_assignments', 'client', r.g(1), after: {'assignments': rows.length});
        return {'count': rows.length};
      }),
      DemoRoute('GET', r'/clients/([^/]+)/attachments', (r) => [
            for (final a in _db.table('client_attachments').where((x) => x['client_id'] == r.g(1)))
              {'id': a['id'], 'file_name': a['file_name'], 'created_at': a['created_at'], 'url': 'https://demo.example.com/files/${Uri.encodeComponent('${a['file_name']}')}?token=demo'},
          ]),
      DemoRoute('POST', r'/clients/([^/]+)/attachments', (r) {
        _needClient(r.g(1));
        final name = _s(r.json['file_name']);
        if (name == null) throw DemoError('No file uploaded');
        final safe = name.replaceAll(RegExp(r'[^\w.\- ]'), '_');
        final row = _db.insert('client_attachments', {'client_id': r.g(1), 'file_name': safe, 'storage_path': '${r.g(1)}/${DateTime.now().millisecondsSinceEpoch}-$safe', 'uploaded_by': 'user-$_meId'});
        _audit('add_attachment', 'client', r.g(1), after: {'file': safe});
        return {'id': row['id'], 'file_name': row['file_name'], 'created_at': row['created_at']};
      }),
      DemoRoute('DELETE', r'/clients/([^/]+)/attachments/([^/]+)', (r) {
        final a = _db.table('client_attachments').where((x) => x['id'] == r.g(2) && x['client_id'] == r.g(1)).firstOrNull;
        if (a == null) throw DemoError('Attachment not found', 404);
        _db.remove('client_attachments', a['id']);
        _audit('remove_attachment', 'client', r.g(1), before: {'file': a['file_name']});
        return null;
      }),
    ];

// ───────────────────────── settings ─────────────────────────

String? _checkNum(Map body, String key, num min, num max, {bool integer = false}) {
  final v = body[key];
  if (v == null) return '$key: Required';
  if (v is! num) return '$key: Expected number, received ${v.runtimeType}';
  if (integer && v is! int && v != v.roundToDouble()) return '$key: Expected integer, received float';
  if (v < min) return '$key: Number must be greater than or equal to $min';
  if (v > max) return '$key: Number must be less than or equal to $max';
  return null;
}

Row _validateSettings(String key, Row b) {
  String? err;
  if (key == 'attendance') {
    err = _checkNum(b, 'standard_minutes', 60, 960, integer: true) ??
        (b['overtime_enabled'] is bool ? null : 'overtime_enabled: Required') ??
        _checkNum(b, 'overtime_rate_per_hour', 0, 100000) ??
        _checkNum(b, 'overtime_rounding_minutes', 1, 60, integer: true) ??
        (const ['floor', 'nearest', 'ceil'].contains(b['overtime_rounding_mode']) ? null : 'overtime_rounding_mode: Invalid enum value') ??
        _checkNum(b, 'overtime_min_minutes', 0, 480, integer: true) ??
        (b['overtime_excluded_department_ids'] is List ? null : 'overtime_excluded_department_ids: Required') ??
        (RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch('${b['work_start_time']}') ? null : 'work_start_time: Use HH:MM (24-hour)') ??
        _checkNum(b, 'late_grace_minutes', 0, 240, integer: true) ??
        _checkNum(b, 'utc_offset_minutes', -720, 840, integer: true);
  } else {
    final d = b['permission_excess_deduction'];
    err = _checkNum(b, 'casual_leave_days_per_request', 1, 5, integer: true) ??
        _checkNum(b, 'monthly_permission_hours', 0, 40) ??
        _checkNum(b, 'permission_hours_per_request', 0.5, 8) ??
        (d is Map ? null : 'permission_excess_deduction: Required') ??
        (const ['half_day', 'half_month', 'fixed'].contains((d as Map)['mode']) ? null : 'permission_excess_deduction.mode: Invalid enum value') ??
        _checkNum(d, 'fixed_amount', 0, 1e7) ??
        _checkNum(b, 'working_days_per_month', 20, 31, integer: true);
  }
  if (err != null) throw DemoError(err);
  return b;
}

List<DemoRoute> _settingsRoutes() => [
      DemoRoute('GET', r'/settings', (r) => {'attendance': _settings('attendance'), 'leave': _settings('leave')}),
      DemoRoute('PUT', r'/settings/([^/]+)', (r) {
        final key = r.g(1);
        if (key != 'attendance' && key != 'leave') throw DemoError('Unknown settings group', 404);
        final value = _validateSettings(key, r.json);
        final before = _settings(key);
        final existing = _db.byId('app_settings', key);
        if (existing == null) {
          _db.table('app_settings').add({'id': key, 'key': key, 'value': value, 'updated_at': _db.now()});
        } else {
          existing['value'] = value;
          existing['updated_at'] = _db.now();
        }
        _audit('update', 'settings', key, before: before, after: value);
        return value;
      }),
    ];

// ───────────────────────── audit, notifications, dashboard ─────────────────────────

List<DemoRoute> _platformRoutes() => [
      DemoRoute('GET', r'/audit-logs', (r) {
        final from = DateTime.tryParse(r.query['from'] ?? '');
        final to = DateTime.tryParse(r.query['to'] ?? '');
        final rows = _db.table('audit_logs').where((a) {
          final t = DateTime.tryParse('${a['created_at']}');
          if (t == null) return true;
          if (from != null && t.isBefore(from)) return false;
          if (to != null && t.isAfter(to)) return false;
          return true;
        }).toList()
          ..sort((a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
        return _db.paged(r, rows, searchIn: ['actor_email', 'entity_id'], filters: ['entity', 'action']);
      }),
      DemoRoute('GET', r'/notifications', (r) {
        var rows = _db.table('notifications').where((n) => n['user_id'] == _meId);
        if (r.query['unread'] == '1') rows = rows.where((n) => n['is_read'] == false);
        final list = rows.toList()..sort((a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
        final start = ((r.page - 1) * r.pageSize).clamp(0, list.length);
        return {'items': list.skip(start).take(r.pageSize).toList(), 'total': list.length, 'page': r.page, 'pageSize': r.pageSize};
      }),
      DemoRoute('GET', r'/notifications/unread-count', (r) => {'count': _db.table('notifications').where((n) => n['user_id'] == _meId && n['is_read'] == false).length}),
      DemoRoute('POST', r'/notifications/read-all', (r) {
        for (final n in _db.table('notifications')) {
          if (n['user_id'] == _meId) n['is_read'] = true;
        }
        return {'ok': true};
      }),
      DemoRoute('PATCH', r'/notifications/([^/]+)(?:/read)?', (r) {
        final n = _db.table('notifications').where((x) => x['id'] == r.g(1) && x['user_id'] == _meId).firstOrNull;
        if (n == null) throw DemoError('Notification not found', 404);
        n['is_read'] = true;
        return {'id': n['id']};
      }),
      DemoRoute('GET', r'/dashboard/summary', (r) => _dashboard()),
    ];

Map<String, dynamic> _dashboard() {
  final out = <String, dynamic>{};
  final emps = _db.table('employees');
  final active = emps.where((e) => e['employment_status'] == 'active').toList();
  out['activeEmployees'] = active.length;
  out['totalEmployees'] = emps.length;
  final byDept = <String, int>{};
  for (final e in active) {
    final n = (e['department'] as Map?)?['name'] as String? ?? 'Unassigned';
    byDept[n] = (byDept[n] ?? 0) + 1;
  }
  out['employeesByDepartment'] = [for (final e in byDept.entries) {'name': e.key, 'value': e.value}];
  out['departments'] = _db.table('departments').where((d) => d['is_active'] != false).length;

  final now = DateTime.now();
  final monthStart = DateTime(now.year, now.month, 1);
  final clients = _db.table('clients');
  out['activeClients'] = clients.where((c) => c['status'] == 'active').length;
  out['newClientsThisMonth'] = clients.where((c) {
    final t = DateTime.tryParse('${c['created_at']}')?.toLocal();
    return t != null && !t.isBefore(monthStart);
  }).length;
  final cs = <String, int>{};
  for (final c in clients) {
    cs['${c['status']}'] = (cs['${c['status']}'] ?? 0) + 1;
  }
  out['clientsByStatus'] = [for (final e in cs.entries) {'name': e.key, 'value': e.value}];

  final today = _ymd(now);
  final videos = _db.table('videos');
  final done = videos.where((v) => const ['approved', 'delivered'].contains(v['stage'])).length;
  out['videosPlanned'] = videos.length;
  out['videosCompleted'] = done;
  out['videosPending'] = videos.length - done;
  out['pendingDeliveries'] = videos.where((v) => v['stage'] != 'delivered').length;
  final vs = <String, int>{};
  for (final v in videos) {
    vs['${v['stage']}'] = (vs['${v['stage']}'] ?? 0) + 1;
  }
  out['videosByStage'] = [for (final e in vs.entries) {'name': e.key, 'value': e.value}];
  out['delayedVideos'] = videos.where((v) {
    final d = v['expected_delivery_date'];
    return v['stage'] != 'delivered' && d != null && '$d'.substring(0, '$d'.length < 10 ? '$d'.length : 10).compareTo(today) < 0;
  }).length;

  out['projectsInProgress'] = _db.table('client_projects').where((p) => p['status'] == 'active').length;

  final ist = _ymd(DateTime.now().toUtc().add(const Duration(minutes: 330)));
  final att = _db.table('attendance').where((a) => '${a['work_date']}'.startsWith(ist)).toList();
  out['attendanceToday'] = att.where((a) => a['check_in'] != null).length;
  out['onLeaveToday'] = att.where((a) => a['status'] == 'leave').length;

  final equipment = _db.table('equipment');
  final byStatus = <String, int>{};
  var overdueReturns = 0;
  for (final e in equipment) {
    byStatus['${e['status']}'] = (byStatus['${e['status']}'] ?? 0) + 1;
    final embedded = e['assignments'];
    final assignments = embedded is List ? embedded.whereType<Map>().toList() : _db.table('equipment_assignments').where((a) => a['equipment_id'] == e['id']).toList();
    final open = assignments.where((a) => a['actual_return_date'] == null).firstOrNull;
    final exp = open?['expected_return_date'];
    if (open != null && exp != null && '$exp'.compareTo(today) < 0) overdueReturns++;
  }
  out['equipmentAvailable'] = byStatus['available'] ?? 0;
  out['equipmentAssigned'] = (byStatus['assigned'] ?? 0) + (byStatus['in_use'] ?? 0);
  out['equipmentIssues'] = (byStatus['damaged'] ?? 0) + (byStatus['under_maintenance'] ?? 0) + (byStatus['lost'] ?? 0);
  out['equipmentOverdue'] = overdueReturns;

  final month = today.substring(0, 7);
  final txns = _db.table('financial_transactions').where((t) => '${t['txn_date']}'.startsWith(month));
  out['revenueThisMonth'] = txns.where((t) => t['direction'] == 'credit').fold<num>(0, (s, t) => s + _num(t['amount']));
  out['expensesThisMonth'] = txns.where((t) => t['direction'] == 'debit').fold<num>(0, (s, t) => s + _num(t['amount']));
  var outstanding = 0.0;
  var overdue = 0;
  for (final i in _db.table('invoices')) {
    if (!const ['pending', 'partial', 'overdue'].contains(i['status'])) continue;
    final embedded = i['payments'];
    final pays = embedded is List ? embedded.whereType<Map>().toList() : _db.table('client_payments').where((p) => p['invoice_id'] == i['id']).toList();
    final paid = pays.fold<num>(0, (s, p) => s + (p['kind'] == 'refund' ? -_num(p['amount']) : _num(p['amount'])));
    final bal = (_num(i['total_amount']) - paid).toDouble();
    if (bal <= 0) continue;
    outstanding += bal;
    final due = i['due_date'];
    if (i['status'] == 'overdue' || (due != null && '$due'.compareTo(today) < 0)) overdue++;
  }
  out['outstandingPayments'] = outstanding;
  out['overdueInvoices'] = overdue;
  out['payrollPending'] = _db.table('salary_payments').where((p) => p['status'] == 'pending').length;
  return out;
}
