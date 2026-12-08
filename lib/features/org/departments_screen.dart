import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/paged_table.dart';

class DepartmentsScreen extends StatelessWidget {
  const DepartmentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return DefaultTabController(
      length: 2,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Column(children: [
            const PageHeader(title: 'Departments & Designations', subtitle: 'Organise teams and job titles. Add your own beyond the defaults.'),
            Align(alignment: Alignment.centerLeft, child: const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: 'Departments'), Tab(text: 'Designations')])),
          ]),
        ),
        Expanded(
          child: TabBarView(children: [
            _OrgList(kind: _Kind.department, canCreate: auth.can('departments', 'create'), canEdit: auth.can('departments', 'edit'), canDelete: auth.can('departments', 'delete')),
            _OrgList(kind: _Kind.designation, canCreate: auth.can('departments', 'create'), canEdit: auth.can('departments', 'edit'), canDelete: auth.can('departments', 'delete')),
          ]),
        ),
      ]),
    );
  }
}

enum _Kind { department, designation }

class _OrgList extends StatefulWidget {
  const _OrgList({required this.kind, required this.canCreate, required this.canEdit, required this.canDelete});
  final _Kind kind;
  final bool canCreate, canEdit, canDelete;

  @override
  State<_OrgList> createState() => _OrgListState();
}

class _OrgListState extends State<_OrgList> with AutomaticKeepAliveClientMixin {
  late final PagedController _c;
  bool get _isDept => widget.kind == _Kind.department;
  String get _path => _isDept ? '/org/departments' : '/org/designations';
  String get _label => _isDept ? 'department' : 'designation';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _c = PagedController(context.read<ApiClient>(), _path);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _edit([Map<String, dynamic>? row]) async {
    final api = context.read<ApiClient>();
    final name = TextEditingController(text: row?['name'] as String? ?? '');
    final desc = TextEditingController(text: row?['description'] as String? ?? '');
    String? deptId = row?['department_id'] as String?;
    bool active = row?['is_active'] as bool? ?? true;
    List<Map<String, dynamic>> depts = [];
    if (!_isDept) {
      try {
        depts = await context.read<ApiClient>().get('/org/departments', query: {'pageSize': 100}).then((r) => (r['items'] as List).cast<Map<String, dynamic>>());
      } catch (_) {}
    }
    if (!mounted) return;
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dc) {
        String? error;
        return StatefulBuilder(builder: (dc, setS) {
          return AlertDialog(
            title: Text(row == null ? 'Add $_label' : 'Edit $_label'),
            content: SizedBox(
              width: 420,
              child: Form(
                key: formKey,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextFormField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Name'), validator: (v) => (v == null || v.trim().length < 2) ? 'Enter at least 2 characters' : null),
                  const SizedBox(height: 14),
                  if (_isDept)
                    TextFormField(controller: desc, decoration: const InputDecoration(labelText: 'Description (optional)'))
                  else
                    DropdownButtonFormField<String?>(
                      initialValue: deptId,
                      decoration: const InputDecoration(labelText: 'Department'),
                      items: [const DropdownMenuItem(value: null, child: Text('— None —')), for (final d in depts) DropdownMenuItem(value: d['id'] as String, child: Text(d['name'] as String))],
                      onChanged: (v) => deptId = v,
                    ),
                  const SizedBox(height: 8),
                  SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Active'), value: active, onChanged: (v) => setS(() => active = v)),
                  if (error != null) Align(alignment: Alignment.centerLeft, child: Text(error!, style: TextStyle(color: Theme.of(dc).colorScheme.error))),
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  final body = <String, dynamic>{
                    'name': name.text.trim(),
                    'is_active': active,
                    if (_isDept) 'description': desc.text.trim().isEmpty ? null : desc.text.trim() else 'department_id': deptId,
                  };
                  try {
                    row == null ? await api.post(_path, body) : await api.put('$_path/${row['id']}', body);
                    if (dc.mounted) Navigator.pop(dc, true);
                  } catch (e) {
                    setS(() => error = errorText(e));
                  }
                },
                child: const Text('Save'),
              ),
            ],
          );
        });
      },
    );
    name.dispose();
    desc.dispose();
    if (saved == true) _c.load();
  }

  Future<void> _delete(Map<String, dynamic> row) async {
    final ok = await confirmDialog(context, title: 'Delete $_label?', message: '"${row['name']}" will be removed. Employees using it will be left unassigned.', confirmLabel: 'Delete', destructive: true);
    if (!ok || !mounted) return;
    try {
      await context.read<ApiClient>().delete('$_path/${row['id']}');
      _c.load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(padding: const EdgeInsets.all(24), children: [
      if (widget.canCreate) Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: Text('Add $_label'))),
      if (widget.canCreate) const SizedBox(height: 12),
      PagedTable(
        controller: _c,
        emptyMessage: 'No ${_label}s yet',
        columns: [
          TableColumn('Name', (r) => Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600))),
          if (_isDept) TableColumn('Description', (r) => Text(r['description'] as String? ?? '—')) else TableColumn('Department', (r) => Text((r['department'] as Map?)?['name'] as String? ?? '—')),
          TableColumn('Status', (r) => StatusBadge((r['is_active'] as bool) ? 'active' : 'inactive')),
        ],
        mobileTitle: (r) => Text(r['name'] as String),
        mobileSubtitle: (r) => Text(_isDept ? (r['description'] as String? ?? '') : ((r['department'] as Map?)?['name'] as String? ?? '')),
        rowActions: (widget.canEdit || widget.canDelete)
            ? (r) => Row(mainAxisSize: MainAxisSize.min, children: [
                  if (widget.canEdit) IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _edit(r)),
                  if (widget.canDelete) IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => _delete(r)),
                ])
            : null,
      ),
    ]);
  }
}
