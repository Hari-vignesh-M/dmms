import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import 'client_form.dart';

const teams = {'coordinator': 'Coordinator', 'editing': 'Video editing', 'cameraman': 'Cameraman', 'meta': 'Meta marketing'};

class ClientDetailScreen extends StatefulWidget {
  const ClientDetailScreen({super.key, required this.id});
  final String id;

  @override
  State<ClientDetailScreen> createState() => _ClientDetailScreenState();
}

class _ClientDetailScreenState extends State<ClientDetailScreen> {
  Map<String, dynamic>? _client;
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
      _client = await _api.get('/clients/${widget.id}') as Map<String, dynamic>;
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(context, title: 'Delete client?', message: '"${_client!['business_name']}" and its assignments and attachments will be permanently removed.', confirmLabel: 'Delete', destructive: true);
    if (!ok || !mounted) return;
    try {
      await _api.delete('/clients/${widget.id}');
      if (mounted) context.go('/clients');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (_loading && _client == null) return const LoadingView();
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    final c = _client!;
    return DefaultTabController(
      length: 3,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextButton.icon(onPressed: () => context.go('/clients'), icon: const Icon(Icons.arrow_back, size: 18), label: const Text('All clients')),
            PageHeader(
              title: c['business_name'] as String,
              subtitle: '${c['client_code']} · ${c['business_category'] ?? 'No category'}',
              actions: [
                StatusBadge(c['status'] as String),
                if (auth.can('clients', 'edit')) OutlinedButton.icon(onPressed: () async { if (await showClientForm(context, _api, row: c)) _load(); }, icon: const Icon(Icons.edit_outlined), label: const Text('Edit')),
                if (auth.can('clients', 'delete')) OutlinedButton.icon(onPressed: _delete, icon: const Icon(Icons.delete_outline), label: const Text('Delete')),
              ],
            ),
            const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: 'Overview'), Tab(text: 'Team'), Tab(text: 'Attachments')]),
          ]),
        ),
        Expanded(
          child: TabBarView(children: [
            _Overview(c: c),
            _Team(clientId: widget.id, canAssign: auth.can('clients', 'assign'), onChanged: _load),
            _Attachments(clientId: widget.id, canEdit: auth.can('clients', 'edit')),
          ]),
        ),
      ]),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.c});
  final Map<String, dynamic> c;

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
    final kpis = [
      KpiCard(label: 'Monthly package', value: money(c['monthly_package_amount'] as num?), icon: Icons.payments_outlined, hint: StatusBadge.pretty(c['payment_frequency'] as String)),
      KpiCard(label: 'Collected', value: money(c['collected_amount'] as num?), icon: Icons.check_circle_outline),
      KpiCard(label: 'Pending', value: money(c['pending_amount'] as num?), icon: Icons.hourglass_bottom_outlined),
      KpiCard(label: 'Videos / month', value: '${c['videos_per_month']}', icon: Icons.videocam_outlined, hint: '${c['videos_per_week']} per week'),
    ];
    return ListView(padding: const EdgeInsets.all(24), children: [
      LayoutBuilder(builder: (context, cs) {
        final cols = cs.maxWidth >= 1100 ? 4 : cs.maxWidth >= 640 ? 2 : 1;
        final w = (cs.maxWidth - (cols - 1) * 16) / cols;
        return Wrap(spacing: 16, runSpacing: 16, children: [for (final k in kpis) SizedBox(width: w, child: k)]);
      }),
      const SizedBox(height: 20),
      AppCard(
        child: Wrap(spacing: 32, runSpacing: 20, children: [
          f('Contact person', c['contact_person'] as String?),
          f('Phone', c['phone'] as String?),
          f('WhatsApp', c['whatsapp'] as String?),
          f('Email', c['email'] as String?),
          f('Instagram', c['instagram'] as String?),
          f('Facebook', c['facebook'] as String?),
          f('Project start', dateText(c['project_start_date'])),
          f('Project end', dateText(c['project_end_date'])),
          f('Payment due day', c['payment_due_day'] == null ? null : 'Day ${c['payment_due_day']} of month'),
          f('Coordinator', (c['coordinator'] as Map?)?['full_name'] as String?),
          f('Notes', c['notes'] as String?),
        ]),
      ),
    ]);
  }
}

/// Several employees per team can be assigned to one client.
class _Team extends StatefulWidget {
  const _Team({required this.clientId, required this.canAssign, required this.onChanged});
  final String clientId;
  final bool canAssign;
  final VoidCallback onChanged;

  @override
  State<_Team> createState() => _TeamState();
}

class _TeamState extends State<_Team> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  String? _error;

  ApiClient get _api => context.read<ApiClient>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _rows = ((await _api.get('/clients/${widget.clientId}/assignments')) as List).cast<Map<String, dynamic>>();
      _error = null;
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save(List<Map<String, String>> next) async {
    try {
      await _api.put('/clients/${widget.clientId}/assignments', {'assignments': next});
      await _load();
      widget.onChanged();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  List<Map<String, String>> get _current => [for (final r in _rows) {'employee_id': (r['employee'] as Map)['id'] as String, 'team': r['team'] as String}];

  Future<void> _add() async {
    List<Map<String, dynamic>> emps;
    try {
      emps = await Lookups(_api).employees();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    String team = 'editing';
    final picked = <String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, setS) => AlertDialog(
          title: const Text('Assign team members'),
          content: SizedBox(
            width: 460,
            height: 420,
            child: Column(children: [
              DropdownButtonFormField<String>(
                initialValue: team,
                decoration: const InputDecoration(labelText: 'Team'),
                items: [for (final e in teams.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setS(() => team = v ?? team),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ListView(children: [
                  for (final e in emps)
                    CheckboxListTile(
                      dense: true,
                      value: picked.contains(e['id']),
                      title: Text(e['full_name'] as String),
                      subtitle: Text((e['department'] as Map?)?['name'] as String? ?? ''),
                      onChanged: (v) => setS(() => v == true ? picked.add(e['id'] as String) : picked.remove(e['id'] as String)),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')),
            FilledButton(onPressed: picked.isEmpty ? null : () => Navigator.pop(dc, true), child: const Text('Assign')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final next = _current;
    for (final id in picked) {
      if (!next.any((a) => a['employee_id'] == id && a['team'] == team)) next.add({'employee_id': id, 'team': team});
    }
    await _save(next);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView();
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    return ListView(padding: const EdgeInsets.all(24), children: [
      if (widget.canAssign) Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: _add, icon: const Icon(Icons.person_add_alt_1_outlined), label: const Text('Assign people'))),
      if (widget.canAssign) const SizedBox(height: 12),
      for (final team in teams.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(team.value, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 10),
              if (_rows.where((r) => r['team'] == team.key).isEmpty) Text('No one assigned', style: Theme.of(context).textTheme.bodySmall),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final r in _rows.where((r) => r['team'] == team.key))
                  Chip(
                    avatar: CircleAvatar(child: Text(initials((r['employee'] as Map)['full_name'] as String), style: const TextStyle(fontSize: 10))),
                    label: Text((r['employee'] as Map)['full_name'] as String),
                    onDeleted: widget.canAssign ? () => _save(_current.where((a) => !(a['employee_id'] == (r['employee'] as Map)['id'] && a['team'] == r['team'])).toList()) : null,
                  ),
              ]),
            ]),
          ),
        ),
    ]);
  }
}

class _Attachments extends StatefulWidget {
  const _Attachments({required this.clientId, required this.canEdit});
  final String clientId;
  final bool canEdit;

  @override
  State<_Attachments> createState() => _AttachmentsState();
}

class _AttachmentsState extends State<_Attachments> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true, _uploading = false;
  String? _error;

  ApiClient get _api => context.read<ApiClient>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _rows = ((await _api.get('/clients/${widget.clientId}/attachments')) as List).cast<Map<String, dynamic>>();
      _error = null;
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _upload() async {
    final res = await FilePicker.platform.pickFiles(withData: true);
    final file = res?.files.firstOrNull;
    if (file == null || file.bytes == null) return;
    if (file.size > 10 * 1024 * 1024) {
      if (mounted) showMessage(context, 'Files must be 10 MB or smaller', error: true);
      return;
    }
    setState(() => _uploading = true);
    try {
      await _api.upload('/clients/${widget.clientId}/attachments', file);
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _uploading = false);
  }

  Future<void> _remove(Map<String, dynamic> a) async {
    if (!await confirmDialog(context, title: 'Remove attachment?', message: a['file_name'] as String, confirmLabel: 'Remove', destructive: true) || !mounted) return;
    try {
      await _api.delete('/clients/${widget.clientId}/attachments/${a['id']}');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView();
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    return ListView(padding: const EdgeInsets.all(24), children: [
      if (widget.canEdit) Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: _uploading ? null : _upload, icon: const Icon(Icons.upload_file), label: Text(_uploading ? 'Uploading…' : 'Upload file'))),
      if (widget.canEdit) const SizedBox(height: 12),
      AppCard(
        padding: EdgeInsets.zero,
        child: _rows.isEmpty
            ? const EmptyView(message: 'No attachments yet', icon: Icons.attach_file)
            : Column(children: [
                for (final a in _rows)
                  ListTile(
                    leading: const Icon(Icons.insert_drive_file_outlined),
                    title: Text(a['file_name'] as String),
                    subtitle: Text(dateTimeText(a['created_at'])),
                    trailing: widget.canEdit ? IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline), onPressed: () => _remove(a)) : null,
                    onTap: a['url'] == null ? null : () => showMessage(context, 'Secure link (valid for 1 hour): ${a['url']}'),
                  ),
              ]),
      ),
    ]);
  }
}
