import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../access/permission_matrix.dart';
import 'employee_form.dart';
import 'reset_password_dialog.dart';

class EmployeeDetailScreen extends StatefulWidget {
  const EmployeeDetailScreen({super.key, required this.id});
  final String id;

  @override
  State<EmployeeDetailScreen> createState() => _EmployeeDetailScreenState();
}

class _EmployeeDetailScreenState extends State<EmployeeDetailScreen> {
  Map<String, dynamic>? _emp;
  String? _error;
  bool _loading = true;

  ApiClient get _api => context.read<ApiClient>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _emp = await _api.get('/employees/${widget.id}') as Map<String, dynamic>;
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _toggleActive() async {
    final active = _emp!['employment_status'] != 'inactive';
    final ok = await confirmDialog(
      context,
      title: active ? 'Deactivate employee?' : 'Reactivate employee?',
      message: active ? '${_emp!['full_name']} will be signed out and unable to log in. Their records are kept.' : '${_emp!['full_name']} will be able to log in again.',
      confirmLabel: active ? 'Deactivate' : 'Reactivate',
      destructive: active,
    );
    if (!ok || !mounted) return;
    try {
      await _api.post('/employees/${widget.id}/${active ? 'deactivate' : 'reactivate'}');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (_loading && _emp == null) return const LoadingView();
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    final e = _emp!;
    final showSensitive = auth.can('employee_sensitive', 'view');
    final showPerms = auth.can('roles_permissions', 'view');
    final tabs = [const Tab(text: 'Overview'), if (showSensitive) const Tab(text: 'Salary & bank'), if (showPerms) const Tab(text: 'Permissions')];

    return DefaultTabController(
      length: tabs.length,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextButton.icon(onPressed: () => context.go('/employees'), icon: const Icon(Icons.arrow_back, size: 18), label: const Text('All employees')),
            PageHeader(
              title: e['full_name'] as String,
              subtitle: '${e['employee_code']} · ${(e['designation'] as Map?)?['name'] ?? (e['role'] as Map?)?['name'] ?? ''}',
              actions: [
                StatusBadge(e['employment_status'] as String),
                if (auth.can('employees', 'edit')) OutlinedButton.icon(onPressed: () async { if (await showEmployeeForm(context, _api, row: e)) _load(); }, icon: const Icon(Icons.edit_outlined), label: const Text('Edit')),
                if (auth.can('employees', 'edit') && e['id'] != auth.employeeId && e['user_id'] != null)
                  OutlinedButton.icon(onPressed: () => showResetPasswordDialog(context, _api, e), icon: const Icon(Icons.key_outlined), label: const Text('Reset password')),
                if (auth.can('employees', 'edit') && e['id'] != auth.employeeId)
                  OutlinedButton.icon(onPressed: _toggleActive, icon: Icon(e['employment_status'] == 'inactive' ? Icons.check_circle_outline : Icons.block), label: Text(e['employment_status'] == 'inactive' ? 'Reactivate' : 'Deactivate')),
              ],
            ),
            TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: tabs),
          ]),
        ),
        Expanded(
          child: TabBarView(children: [
            _Overview(emp: e),
            if (showSensitive) _Sensitive(id: widget.id, canEdit: auth.can('employee_sensitive', 'edit')),
            if (showPerms) _Overrides(emp: e, canEdit: auth.can('roles_permissions', 'assign')),
          ]),
        ),
      ]),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.emp});
  final Map<String, dynamic> emp;

  @override
  Widget build(BuildContext context) {
    Widget f(String label, String? v) => SizedBox(
          width: 240,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 2),
            Text((v == null || v.isEmpty) ? '—' : v, style: Theme.of(context).textTheme.titleSmall),
          ]),
        );
    return ListView(padding: const EdgeInsets.all(24), children: [
      AppCard(
        child: Wrap(spacing: 32, runSpacing: 20, children: [
          f('Email', emp['email'] as String?),
          f('Phone', emp['phone'] as String?),
          f('Date of joining', dateText(emp['date_of_joining'])),
          f('Department', (emp['department'] as Map?)?['name'] as String?),
          f('Designation', (emp['designation'] as Map?)?['name'] as String?),
          f('Role', (emp['role'] as Map?)?['name'] as String?),
          f('Reporting manager', (emp['manager'] as Map?)?['full_name'] as String?),
          f('Address', emp['address'] as String?),
          f('Emergency contact', [emp['emergency_contact_name'], emp['emergency_contact_phone']].where((x) => x != null && '$x'.isNotEmpty).join(' · ')),
        ]),
      ),
    ]);
  }
}

/// Salary and bank account — only rendered with employee_sensitive:view; account numbers are masked.
class _Sensitive extends StatefulWidget {
  const _Sensitive({required this.id, required this.canEdit});
  final String id;
  final bool canEdit;

  @override
  State<_Sensitive> createState() => _SensitiveState();
}

class _SensitiveState extends State<_Sensitive> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _editing = false, _saving = false;
  final _salary = TextEditingController();
  final _bank = TextEditingController();
  final _holder = TextEditingController();
  final _acc = TextEditingController();
  final _ifsc = TextEditingController();
  final _branch = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_salary, _bank, _holder, _acc, _ifsc, _branch]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _data = await context.read<ApiClient>().get('/employees/${widget.id}/sensitive') as Map<String, dynamic>;
      final b = _data!['bank'] as Map?;
      _salary.text = _data!['basic_salary']?.toString() ?? '';
      _bank.text = b?['bank_name'] ?? '';
      _holder.text = b?['account_holder'] ?? '';
      _ifsc.text = b?['ifsc_code'] ?? '';
      _branch.text = b?['branch'] ?? '';
      _acc.clear();
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await context.read<ApiClient>().put('/employees/${widget.id}/sensitive', {
        if (_salary.text.trim().isNotEmpty) 'basic_salary': double.parse(_salary.text.trim()),
        'bank_name': nullIfEmpty(_bank.text),
        'account_holder': nullIfEmpty(_holder.text),
        if (_acc.text.trim().isNotEmpty) 'account_number': _acc.text.trim(),
        'ifsc_code': nullIfEmpty(_ifsc.text),
        'branch': nullIfEmpty(_branch.text),
      });
      _editing = false;
      await _load();
      if (mounted) showMessage(context, 'Saved');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    if (_data == null) return const LoadingView();
    final b = _data!['bank'] as Map?;
    final t = Theme.of(context).textTheme;
    Widget row(String l, String v) => Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [SizedBox(width: 180, child: Text(l, style: t.bodySmall)), Text(v.isEmpty ? '—' : v, style: t.titleSmall)]));

    return ListView(padding: const EdgeInsets.all(24), children: [
      Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: AppCard(
            child: Form(
              key: _form,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('Salary & bank details', style: t.titleMedium)),
                  if (widget.canEdit && !_editing) OutlinedButton.icon(onPressed: () => setState(() => _editing = true), icon: const Icon(Icons.edit_outlined), label: const Text('Edit')),
                ]),
                const SizedBox(height: 4),
                Text('Visible only to authorised roles. Access is logged.', style: t.bodySmall),
                const SizedBox(height: 16),
                if (!_editing) ...[
                  row('Basic salary', money(_data!['basic_salary'] as num?)),
                  row('Bank', b?['bank_name'] ?? ''),
                  row('Account holder', b?['account_holder'] ?? ''),
                  row('Account number', b?['account_number_masked'] ?? ''),
                  row('IFSC', b?['ifsc_code'] ?? ''),
                  row('Branch', b?['branch'] ?? ''),
                ] else ...[
                  TextFormField(controller: _salary, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Basic salary (₹)'), validator: (v) => (v != null && v.trim().isNotEmpty && double.tryParse(v.trim()) == null) ? 'Enter a number' : null),
                  const SizedBox(height: 14),
                  TextFormField(controller: _bank, decoration: const InputDecoration(labelText: 'Bank name')),
                  const SizedBox(height: 14),
                  TextFormField(controller: _holder, decoration: const InputDecoration(labelText: 'Account holder')),
                  const SizedBox(height: 14),
                  TextFormField(controller: _acc, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Account number', helperText: b?['account_number_masked'] != null ? 'Leave blank to keep ${b!['account_number_masked']}' : null), validator: (v) => (v != null && v.trim().isNotEmpty && !RegExp(r'^\d{6,20}$').hasMatch(v.trim())) ? '6–20 digits' : null),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(child: TextFormField(controller: _ifsc, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'IFSC'), validator: (v) => (v != null && v.trim().isNotEmpty && !RegExp(r'^[A-Za-z]{4}0[A-Za-z0-9]{6}$').hasMatch(v.trim())) ? 'Invalid IFSC' : null)),
                    const SizedBox(width: 12),
                    Expanded(child: TextFormField(controller: _branch, decoration: const InputDecoration(labelText: 'Branch'))),
                  ]),
                  const SizedBox(height: 18),
                  Row(children: [
                    FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
                    const SizedBox(width: 10),
                    TextButton(onPressed: () => setState(() => _editing = false), child: const Text('Cancel')),
                  ]),
                ],
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// Per-employee overrides on top of the role's permissions.
class _Overrides extends StatefulWidget {
  const _Overrides({required this.emp, required this.canEdit});
  final Map<String, dynamic> emp;
  final bool canEdit;

  @override
  State<_Overrides> createState() => _OverridesState();
}

class _OverridesState extends State<_Overrides> {
  List<Map<String, dynamic>> _modules = [];
  Set<String> _role = {};
  Set<String> _saved = {};
  Set<String> _draft = {};
  bool _loading = true, _saving = false;
  bool _isSuper = false;
  String? _error;

  ApiClient get _api => context.read<ApiClient>();
  bool get _dirty => !(_saved.length == _draft.length && _saved.containsAll(_draft));

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final roleId = widget.emp['role_id'] as String;
      _isSuper = (await _api.get('/access/roles') as List).cast<Map<String, dynamic>>().any((r) => r['id'] == roleId && r['is_super_admin'] == true);
      final r = await Future.wait([_api.get('/access/modules'), _api.get('/access/roles/$roleId/permissions'), _api.get('/access/employees/${widget.emp['id']}/permissions')]);
      _modules = ((r[0] as Map)['modules'] as List).cast<Map<String, dynamic>>();
      _role = {for (final p in (r[1] as Map)['permissions'] as List) p as String};
      final overrides = ((r[2] as Map)['overrides'] as List).cast<Map<String, dynamic>>();
      final eff = {..._role};
      for (final o in overrides) {
        o['granted'] == true ? eff.add(o['key'] as String) : eff.remove(o['key'] as String);
      }
      _saved = eff;
      _draft = {...eff};
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final overrides = <Map<String, dynamic>>[];
    for (final k in _draft.difference(_role)) {
      overrides.add({'key': k, 'granted': true});
    }
    for (final k in _role.difference(_draft)) {
      overrides.add({'key': k, 'granted': false});
    }
    try {
      await _api.put('/access/employees/${widget.emp['id']}/permissions', {'overrides': overrides});
      _saved = {..._draft};
      if (mounted) showMessage(context, 'Employee permissions saved');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView();
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    return ListView(padding: const EdgeInsets.all(24), children: [
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_isSuper ? 'Super Admin has full access to every module.' : 'Start from the role "${(widget.emp['role'] as Map?)?['name']}", then grant extra access (green outline) or revoke some (red outline) for this person only.', style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 16),
          PermissionMatrix(
            modules: _modules,
            selected: _isSuper ? {for (final m in _modules) for (final a in permissionActions) '${m['key']}:$a'} : _draft,
            inherited: _isSuper ? null : _role,
            readOnly: !widget.canEdit || _isSuper,
            onChanged: (k, v) => setState(() => v ? _draft.add(k) : _draft.remove(k)),
          ),
          if (widget.canEdit && !_isSuper) ...[
            const SizedBox(height: 18),
            Row(children: [
              FilledButton(onPressed: (_dirty && !_saving) ? _save : null, child: Text(_saving ? 'Saving…' : 'Save overrides')),
              const SizedBox(width: 10),
              TextButton(onPressed: () => setState(() => _draft = {..._role}), child: const Text('Reset to role')),
            ]),
          ],
        ]),
      ),
    ]);
  }
}
