import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/paged_table.dart';

const shootStatuses = ['scheduled', 'in_progress', 'completed', 'cancelled'];

class ShootsScreen extends StatefulWidget {
  const ShootsScreen({super.key});

  @override
  State<ShootsScreen> createState() => _ShootsScreenState();
}

class _ShootsScreenState extends State<ShootsScreen> {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/shoots');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _form([Map<String, dynamic>? row]) async {
    final api = context.read<ApiClient>();
    late List<Map<String, dynamic>> clients, emps, projects;
    try {
      final r = await Future.wait([api.get('/clients', query: {'pageSize': 100}), Lookups(api).employees(), api.get('/projects', query: {'pageSize': 100})]);
      clients = ((r[0] as Map)['items'] as List).cast<Map<String, dynamic>>();
      emps = r[1] as List<Map<String, dynamic>>;
      projects = ((r[2] as Map)['items'] as List).cast<Map<String, dynamic>>();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    String? clientId = row?['client_id'] as String?;
    String? projectId = row?['project_id'] as String?;
    String? camId = row?['cameraman_id'] as String?;
    DateTime? day = DateTime.tryParse(row?['shoot_date'] as String? ?? '') ?? DateTime.now();
    final loc = TextEditingController(text: row?['location'] as String? ?? '');
    final desc = TextEditingController(text: row?['description'] as String? ?? '');
    final planned = TextEditingController(text: '${row?['planned_videos'] ?? 0}');
    final key = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (dc) {
        String? error;
        return StatefulBuilder(builder: (dc, setS) {
          final clientProjects = projects.where((p) => p['client_id'] == clientId).toList();
          if (projectId != null && !clientProjects.any((p) => p['id'] == projectId)) projectId = null;
          return AlertDialog(
            title: Text(row == null ? 'Schedule shoot' : 'Edit shoot'),
            content: SizedBox(
              width: 520,
              child: Form(
                key: key,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    DropdownButtonFormField<String>(
                      initialValue: clientId,
                      decoration: const InputDecoration(labelText: 'Client *'),
                      items: [for (final c in clients) DropdownMenuItem(value: c['id'] as String, child: Text(c['business_name'] as String))],
                      onChanged: (v) => setS(() => clientId = v),
                      validator: (v) => v == null ? 'Required' : null,
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String?>(
                      key: ValueKey('proj-$clientId'),
                      initialValue: projectId,
                      decoration: const InputDecoration(labelText: 'Project'),
                      items: [const DropdownMenuItem(value: null, child: Text('— None —')), for (final p in clientProjects) DropdownMenuItem(value: p['id'] as String, child: Text(p['name'] as String))],
                      onChanged: (v) => projectId = v,
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String?>(
                      initialValue: camId,
                      decoration: const InputDecoration(labelText: 'Cameraman'),
                      items: [const DropdownMenuItem(value: null, child: Text('— Unassigned —')), for (final e in emps) DropdownMenuItem(value: e['id'] as String, child: Text(e['full_name'] as String))],
                      onChanged: (v) => camId = v,
                    ),
                    const SizedBox(height: 14),
                    InkWell(
                      onTap: () async {
                        final d = await showDatePicker(context: dc, initialDate: day ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
                        if (d != null) setS(() => day = d);
                      },
                      child: InputDecorator(decoration: const InputDecoration(labelText: 'Shoot date *', suffixIcon: Icon(Icons.calendar_today_outlined, size: 18)), child: Text(dateText(day?.toIso8601String()))),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(controller: loc, decoration: const InputDecoration(labelText: 'Location / site')),
                    const SizedBox(height: 14),
                    TextFormField(controller: desc, maxLines: 2, decoration: const InputDecoration(labelText: 'Shoot description')),
                    const SizedBox(height: 14),
                    TextFormField(controller: planned, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Planned videos'), validator: (v) => int.tryParse((v ?? '').trim()) == null ? 'Whole number' : null),
                    if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: TextStyle(color: Theme.of(dc).colorScheme.error))),
                  ]),
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (!key.currentState!.validate()) return;
                  final body = {
                    'client_id': clientId,
                    'project_id': projectId,
                    'cameraman_id': camId,
                    'shoot_date': ymd(day!),
                    'location': nullIfEmpty(loc.text),
                    'description': nullIfEmpty(desc.text),
                    'planned_videos': int.parse(planned.text.trim()),
                  };
                  try {
                    row == null ? await api.post('/shoots', body) : await api.put('/shoots/${row['id']}', body);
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
    for (final c in [loc, desc, planned]) {
      c.dispose();
    }
    if (saved == true) _c.load();
  }

  Future<void> _open(Map<String, dynamic> row) async {
    await showDialog<void>(context: context, builder: (_) => _ShootDialog(shoot: row, onEdit: () => _form(row)));
    _c.load();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      PageHeader(
        title: 'Cameraman team',
        subtitle: 'Shoot schedule, progress and raw footage links.',
        actions: [if (auth.can('cameraman', 'create')) FilledButton.icon(onPressed: () => _form(), icon: const Icon(Icons.add), label: const Text('Schedule shoot'))],
      ),
      PagedTable(
        controller: _c,
        emptyMessage: 'No shoots scheduled',
        onRowTap: _open,
        filters: [
          SizedBox(
            width: 180,
            child: DropdownButtonFormField<String?>(
              initialValue: null,
              decoration: const InputDecoration(labelText: 'Status'),
              items: [const DropdownMenuItem(value: null, child: Text('All')), for (final s in shootStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))],
              onChanged: (v) => _c.setFilter('status', v),
            ),
          ),
        ],
        columns: [
          TableColumn('Date', (r) => Text(dateText(r['shoot_date']), style: const TextStyle(fontWeight: FontWeight.w600))),
          TableColumn('Client', (r) => Text((r['client'] as Map?)?['business_name'] as String? ?? '—')),
          TableColumn('Cameraman', (r) => Text((r['cameraman'] as Map?)?['full_name'] as String? ?? 'Unassigned')),
          TableColumn('Location', (r) => Text(r['location'] as String? ?? '—')),
          TableColumn('Videos', (r) => Text('${r['actual_videos']} / ${r['planned_videos']}')),
          TableColumn('Status', (r) => StatusBadge(r['status'] as String)),
        ],
        mobileTitle: (r) => Text('${(r['client'] as Map?)?['business_name'] ?? ''} · ${dateText(r['shoot_date'])}', style: const TextStyle(fontWeight: FontWeight.w600)),
        mobileSubtitle: (r) => Text('${(r['cameraman'] as Map?)?['full_name'] ?? 'Unassigned'} · ${StatusBadge.pretty(r['status'] as String)}'),
        rowActions: (r) => const Icon(Icons.chevron_right),
      ),
    ]);
  }
}

/// Shoot detail: update progress, manage footage links.
class _ShootDialog extends StatefulWidget {
  const _ShootDialog({required this.shoot, required this.onEdit});
  final Map<String, dynamic> shoot;
  final VoidCallback onEdit;

  @override
  State<_ShootDialog> createState() => _ShootDialogState();
}

class _ShootDialogState extends State<_ShootDialog> {
  late Map<String, dynamic> _s = Map.of(widget.shoot);
  List<Map<String, dynamic>> _uploads = [];
  late final TextEditingController _actual = TextEditingController(text: '${_s['actual_videos']}');
  late final TextEditingController _notes = TextEditingController(text: _s['notes'] as String? ?? '');
  bool _loading = true, _saving = false;
  String? _error;

  ApiClient get _api => context.read<ApiClient>();

  @override
  void initState() {
    super.initState();
    _loadUploads();
  }

  @override
  void dispose() {
    _actual.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadUploads() async {
    try {
      _uploads = ((await _api.get('/shoots/${_s['id']}/uploads')) as List).cast<Map<String, dynamic>>();
      _error = null;
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _progress({String? status}) async {
    final n = int.tryParse(_actual.text.trim());
    if (n == null || n < 0) {
      showMessage(context, 'Actual videos must be a whole number', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      _s = await _api.patch('/shoots/${_s['id']}/progress', {'status': ?status, 'actual_videos': n, 'notes': _notes.text.trim()}) as Map<String, dynamic>;
      if (mounted) showMessage(context, 'Progress updated');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _addUpload() async {
    List<Map<String, dynamic>> vids = [];
    try {
      vids = ((await _api.get('/videos', query: {'client_id': _s['client_id'], 'pageSize': 100}))['items'] as List).cast<Map<String, dynamic>>();
    } catch (_) {/* linking a video is optional */}
    if (!mounted) return;
    final name = TextEditingController();
    final link = TextEditingController();
    String? videoId;
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) {
        String? error;
        return StatefulBuilder(
          builder: (dc, setS) => AlertDialog(
            title: const Text('Add footage link'),
            content: SizedBox(
              width: 460,
              child: Form(
                key: key,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextFormField(controller: name, decoration: const InputDecoration(labelText: 'File / clip name *'), validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null),
                  const SizedBox(height: 14),
                  TextFormField(controller: link, decoration: const InputDecoration(labelText: 'Google Drive / storage link *'), validator: (v) => (Uri.tryParse((v ?? '').trim())?.hasScheme ?? false) ? null : 'Enter a full link (https://…)'),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String?>(
                    initialValue: videoId,
                    decoration: const InputDecoration(labelText: 'Attach to video (moves it to "Raw Footage Uploaded")'),
                    isExpanded: true,
                    items: [const DropdownMenuItem(value: null, child: Text('— None —')), for (final v in vids) DropdownMenuItem(value: v['id'] as String, child: Text(v['title'] as String, overflow: TextOverflow.ellipsis))],
                    onChanged: (v) => videoId = v,
                  ),
                  if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: TextStyle(color: Theme.of(dc).colorScheme.error))),
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (!key.currentState!.validate()) return;
                  try {
                    await _api.post('/shoots/${_s['id']}/uploads', {'file_name': name.text.trim(), 'storage_link': link.text.trim(), 'video_id': videoId});
                    if (dc.mounted) Navigator.pop(dc, true);
                  } catch (e) {
                    setS(() => error = errorText(e));
                  }
                },
                child: const Text('Add'),
              ),
            ],
          ),
        );
      },
    );
    name.dispose();
    link.dispose();
    if (ok == true) _loadUploads();
  }

  Future<void> _removeUpload(Map<String, dynamic> u) async {
    if (!await confirmDialog(context, title: 'Remove link?', message: u['file_name'] as String, confirmLabel: 'Remove', destructive: true) || !mounted) return;
    try {
      await _api.delete('/shoots/${_s['id']}/uploads/${u['id']}');
      _loadUploads();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final t = Theme.of(context);
    final canEdit = auth.can('cameraman', 'edit');
    return AlertDialog(
      title: Row(children: [Expanded(child: Text('${(_s['client'] as Map?)?['business_name'] ?? 'Shoot'} · ${dateText(_s['shoot_date'])}')), StatusBadge(_s['status'] as String)]),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${(_s['cameraman'] as Map?)?['full_name'] ?? 'No cameraman assigned'} · ${_s['location'] ?? 'No location'}', style: t.textTheme.bodyMedium),
            if ((_s['description'] as String?)?.isNotEmpty ?? false) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_s['description'] as String, style: t.textTheme.bodySmall)),
            const Divider(height: 28),
            Text('Shooting progress', style: t.textTheme.titleSmall),
            const SizedBox(height: 10),
            Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(width: 160, child: TextField(controller: _actual, enabled: canEdit, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Videos captured (of ${_s['planned_videos']})'))),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(_s['status']),
                  initialValue: _s['status'] as String,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: [for (final s in shootStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))],
                  onChanged: canEdit && !_saving ? (v) => v == null ? null : _progress(status: v) : null,
                ),
              ),
            ]),
            const SizedBox(height: 12),
            TextField(controller: _notes, enabled: canEdit, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes')),
            if (canEdit) Padding(padding: const EdgeInsets.only(top: 10), child: FilledButton(onPressed: _saving ? null : () => _progress(), child: Text(_saving ? 'Saving…' : 'Save progress'))),
            const Divider(height: 28),
            Row(children: [
              Expanded(child: Text('Raw footage', style: t.textTheme.titleSmall)),
              if (auth.can('cameraman', 'create')) TextButton.icon(onPressed: _addUpload, icon: const Icon(Icons.add_link, size: 18), label: const Text('Add link')),
            ]),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            if (_error != null) Text(_error!, style: TextStyle(color: t.colorScheme.error)),
            if (!_loading && _uploads.isEmpty && _error == null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('No footage links yet', style: t.textTheme.bodySmall)),
            for (final u in _uploads)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.movie_outlined),
                title: Text(u['file_name'] as String),
                subtitle: SelectableText('${u['storage_link']}\n${dateTimeText(u['uploaded_at'])}${u['video'] != null ? ' · ${(u['video'] as Map)['title']}' : ''}'),
                trailing: auth.can('cameraman', 'delete') ? IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => _removeUpload(u)) : null,
              ),
          ]),
        ),
      ),
      actions: [
        if (auth.can('cameraman', 'edit')) TextButton(onPressed: () { Navigator.pop(context); widget.onEdit(); }, child: const Text('Edit details')),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      ],
    );
  }
}
