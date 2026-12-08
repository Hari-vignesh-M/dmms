import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/widgets/basics.dart';
import 'permission_matrix.dart';

/// Roles & Permissions: create roles, then tick View/Create/Edit/Delete/Approve/Export/Assign per module.
class AccessScreen extends StatefulWidget {
  const AccessScreen({super.key});

  @override
  State<AccessScreen> createState() => _AccessScreenState();
}

class _AccessScreenState extends State<AccessScreen> {
  List<Map<String, dynamic>> _roles = [];
  List<Map<String, dynamic>> _modules = [];
  String? _roleId;
  Set<String> _saved = {};
  Set<String> _draft = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;

  ApiClient get _api => context.read<ApiClient>();
  Map<String, dynamic>? get _role => _roles.where((r) => r['id'] == _roleId).firstOrNull;
  bool get _dirty => !(_saved.length == _draft.length && _saved.containsAll(_draft));

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init({String? select}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([_api.get('/access/roles'), _api.get('/access/modules')]);
      _roles = (results[0] as List).cast<Map<String, dynamic>>();
      _modules = ((results[1] as Map)['modules'] as List).cast<Map<String, dynamic>>();
      _roleId = select ?? (_roles.any((r) => r['id'] == _roleId) ? _roleId : _roles.firstOrNull?['id'] as String?);
      await _loadRole();
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadRole() async {
    final id = _roleId;
    if (id == null) return;
    final res = await _api.get('/access/roles/$id/permissions') as Map<String, dynamic>;
    _saved = {for (final p in res['permissions'] as List) p as String};
    _draft = {..._saved};
  }

  Future<void> _select(String id) async {
    if (_dirty && !await confirmDialog(context, title: 'Discard changes?', message: 'You have unsaved permission changes for this role.', confirmLabel: 'Discard')) return;
    setState(() {
      _roleId = id;
      _loading = true;
    });
    try {
      await _loadRole();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _api.put('/access/roles/$_roleId/permissions', {'permissions': _draft.toList()});
      _saved = {..._draft};
      if (mounted) showMessage(context, 'Permissions saved');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _roleDialog([Map<String, dynamic>? role]) async {
    final name = TextEditingController(text: role?['name'] as String? ?? '');
    final desc = TextEditingController(text: role?['description'] as String? ?? '');
    final key = GlobalKey<FormState>();
    String? error;
    final id = await showDialog<String>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, setS) => AlertDialog(
          title: Text(role == null ? 'New role' : 'Edit role'),
          content: SizedBox(
            width: 400,
            child: Form(
              key: key,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextFormField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Role name'), validator: (v) => (v == null || v.trim().length < 2) ? 'Enter a name' : null),
                const SizedBox(height: 14),
                TextFormField(controller: desc, decoration: const InputDecoration(labelText: 'Description (optional)')),
                if (error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error!, style: TextStyle(color: Theme.of(dc).colorScheme.error))),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (!key.currentState!.validate()) return;
                final body = {'name': name.text.trim(), 'description': desc.text.trim().isEmpty ? null : desc.text.trim()};
                try {
                  final res = role == null ? await _api.post('/access/roles', body) : await _api.put('/access/roles/${role['id']}', body);
                  if (dc.mounted) Navigator.pop(dc, (res as Map)['id'] as String);
                } catch (e) {
                  setS(() => error = errorText(e));
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    desc.dispose();
    if (id != null) await _init(select: id);
  }

  Future<void> _deleteRole() async {
    final role = _role!;
    final ok = await confirmDialog(context, title: 'Delete role?', message: '"${role['name']}" will be deleted. This only works if no employee uses it.', confirmLabel: 'Delete', destructive: true);
    if (!ok || !mounted) return;
    try {
      await _api.delete('/access/roles/${role['id']}');
      _roleId = null;
      await _init();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (_loading && _roles.isEmpty) return const LoadingView();
    if (_error != null) return ErrorView(message: _error!, onRetry: _init);
    final role = _role;
    final isSuper = role?['is_super_admin'] == true;
    final canEdit = auth.can('roles_permissions', 'assign') && !isSuper;

    return ListView(padding: const EdgeInsets.all(24), children: [
      PageHeader(
        title: 'Roles & Permissions',
        subtitle: 'Control exactly what each role can see and do. Changes apply the next time a user signs in or refreshes.',
        actions: [if (auth.can('roles_permissions', 'create')) FilledButton.icon(onPressed: () => _roleDialog(), icon: const Icon(Icons.add), label: const Text('New role'))],
      ),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 280,
              child: DropdownButtonFormField<String>(
                initialValue: _roleId,
                decoration: const InputDecoration(labelText: 'Role'),
                items: [for (final r in _roles) DropdownMenuItem(value: r['id'] as String, child: Text(r['name'] as String))],
                onChanged: (v) => v == null ? null : _select(v),
              ),
            ),
            if (role != null && !isSuper && auth.can('roles_permissions', 'edit')) OutlinedButton.icon(onPressed: () => _roleDialog(role), icon: const Icon(Icons.edit_outlined), label: const Text('Rename')),
            if (role != null && role['is_system'] != true && auth.can('roles_permissions', 'delete')) OutlinedButton.icon(onPressed: _deleteRole, icon: const Icon(Icons.delete_outline), label: const Text('Delete')),
            if (isSuper) const StatusBadge('approved', label: 'Super Admin — full access, not editable'),
          ]),
          if (role?['description'] != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(role!['description'] as String, style: Theme.of(context).textTheme.bodySmall)),
          const SizedBox(height: 18),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          PermissionMatrix(
            modules: _modules,
            selected: isSuper ? {for (final m in _modules) for (final a in permissionActions) '${m['key']}:$a'} : _draft,
            readOnly: !canEdit,
            onChanged: (k, v) => setState(() => v ? _draft.add(k) : _draft.remove(k)),
          ),
          if (canEdit) ...[
            const SizedBox(height: 18),
            Row(children: [
              FilledButton(onPressed: (_dirty && !_saving) ? _save : null, child: Text(_saving ? 'Saving…' : 'Save permissions')),
              const SizedBox(width: 12),
              if (_dirty) TextButton(onPressed: () => setState(() => _draft = {..._saved}), child: const Text('Reset')),
            ]),
          ],
        ]),
      ),
    ]);
  }
}
