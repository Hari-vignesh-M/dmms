import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../videos/stages.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/paged_table.dart';

const projectStatuses = ['active', 'on_hold', 'completed', 'cancelled'];

/// A video typed into the new-project dialog before the project exists.
class _VideoDraft {
  final title = TextEditingController();
  final link = TextEditingController();
  String? editorId;
  String stage = 'planning';
  void dispose() {
    title.dispose();
    link.dispose();
  }
}

class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key});

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/projects');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _form([Map<String, dynamic>? row]) async {
    final api = context.read<ApiClient>();
    List<Map<String, dynamic>> clients;
    try {
      clients = ((await api.get('/clients', query: {'pageSize': 100}))['items'] as List).cast<Map<String, dynamic>>();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    final name = TextEditingController(text: row?['name'] as String? ?? '');
    final planned = TextEditingController(text: '${row?['videos_planned'] ?? 0}');
    String? clientId = row?['client_id'] as String?;
    String status = row?['status'] as String? ?? 'active';
    DateTime? start = DateTime.tryParse(row?['period_start'] as String? ?? '');
    DateTime? end = DateTime.tryParse(row?['period_end'] as String? ?? '');
    final key = GlobalKey<FormState>();
    final auth = context.read<AuthProvider>();
    final canVideos = row == null && auth.can('videos', 'create');
    final canAssign = auth.can('videos', 'assign');
    final canStage = auth.can('videos', 'edit');
    List<Map<String, dynamic>> employees = [];
    if (canVideos && canAssign) {
      try {
        employees = await Lookups(api).employees();
      } catch (_) {}
    }
    if (!mounted) return;
    final drafts = <_VideoDraft>[];
    final problems = <String>[];
    String? urlOk(String? s) => (s == null || s.trim().isEmpty || (Uri.tryParse(s.trim())?.hasScheme ?? false)) ? null : 'Enter a full link (https://...)';

    final saved = await showDialog<bool>(
      context: context,
      builder: (dc) {
        String? error;
        return StatefulBuilder(builder: (dc, setS) {
          Widget date(String label, DateTime? v, void Function(DateTime) set) => InkWell(
                onTap: () async {
                  final d = await showDatePicker(context: dc, initialDate: v ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
                  if (d != null) setS(() => set(d));
                },
                child: InputDecorator(decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)), child: Text(v == null ? '—' : dateText(v.toIso8601String()))),
              );
          return AlertDialog(
            title: Text(row == null ? 'New project' : 'Edit project'),
            content: SizedBox(
              width: 600,
              child: Form(
                key: key,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    DropdownButtonFormField<String>(
                      initialValue: clientId,
                      decoration: const InputDecoration(labelText: 'Client *'),
                      items: [for (final c in clients) DropdownMenuItem(value: c['id'] as String, child: Text(c['business_name'] as String))],
                      onChanged: (v) => clientId = v,
                      validator: (v) => v == null ? 'Required' : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Project name *'), validator: (v) => (v == null || v.trim().length < 2) ? 'Required' : null),
                    const SizedBox(height: 14),
                    Row(children: [Expanded(child: date('Start', start, (d) => start = d)), const SizedBox(width: 12), Expanded(child: date('End', end, (d) => end = d))]),
                    const SizedBox(height: 14),
                    Row(children: [
                      Expanded(child: TextFormField(controller: planned, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Videos planned'), validator: (v) => int.tryParse((v ?? '').trim()) == null ? 'Whole number' : null)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: status,
                          decoration: const InputDecoration(labelText: 'Status'),
                          items: [for (final s in projectStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))],
                          onChanged: (v) => status = v ?? status,
                        ),
                      ),
                    ]),
                    if (canVideos) ...[
                      const SizedBox(height: 18),
                      Row(children: [
                        Text('Videos', style: Theme.of(dc).textTheme.titleSmall),
                        const Spacer(),
                        TextButton.icon(onPressed: () => setS(() => drafts.add(_VideoDraft())), icon: const Icon(Icons.add, size: 18), label: const Text('Add video')),
                      ]),
                      if (drafts.isEmpty) Align(alignment: Alignment.centerLeft, child: Text('Optional. You can also add videos, assign editors and paste the Drive link later from the project.', style: Theme.of(dc).textTheme.bodySmall)),
                      for (final d in drafts)
                        Container(
                          margin: const EdgeInsets.only(top: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(border: Border.all(color: Theme.of(dc).dividerColor), borderRadius: BorderRadius.circular(12)),
                          child: Column(children: [
                            Row(children: [
                              Expanded(child: TextFormField(controller: d.title, decoration: const InputDecoration(labelText: 'Video title *'), validator: (v) => (v == null || v.trim().length < 2) ? 'Required' : null)),
                              IconButton(
                                tooltip: 'Remove',
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => setS(() => drafts.remove(d)),
                              ),
                            ]),
                            const SizedBox(height: 12),
                            Row(children: [
                              if (canAssign)
                                Expanded(
                                  child: DropdownButtonFormField<String?>(
                                    initialValue: d.editorId,
                                    isExpanded: true,
                                    decoration: const InputDecoration(labelText: 'Assign video editor'),
                                    items: [const DropdownMenuItem(value: null, child: Text('Not assigned yet')), for (final e in employees) DropdownMenuItem(value: e['id'] as String, child: Text(e['full_name'] as String, overflow: TextOverflow.ellipsis))],
                                    onChanged: (v) => d.editorId = v,
                                  ),
                                ),
                              if (canAssign && canStage) const SizedBox(width: 12),
                              if (canStage)
                                Expanded(
                                  child: DropdownButtonFormField<String>(
                                    initialValue: d.stage,
                                    isExpanded: true,
                                    decoration: const InputDecoration(labelText: 'Video status'),
                                    items: [for (final st in videoStages) DropdownMenuItem(value: st, child: Text(stageLabel(st), overflow: TextOverflow.ellipsis))],
                                    onChanged: (v) => d.stage = v ?? d.stage,
                                  ),
                                ),
                            ]),
                            const SizedBox(height: 12),
                            TextFormField(controller: d.link, decoration: const InputDecoration(labelText: 'Video Drive link (add later if not ready)'), validator: urlOk),
                          ]),
                        ),
                    ],
                    if (row != null) Padding(padding: const EdgeInsets.only(top: 14), child: Align(alignment: Alignment.centerLeft, child: Text("To change a video's editor, status or Drive link, open the project and then the video.", style: Theme.of(dc).textTheme.bodySmall))),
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
                    'name': name.text.trim(),
                    'period_start': start == null ? null : ymd(start!),
                    'period_end': end == null ? null : ymd(end!),
                    'videos_planned': int.parse(planned.text.trim()),
                    'status': status,
                  };
                  try {
                    if (row == null) {
                      final created = await api.post('/projects', body) as Map<String, dynamic>;
                      for (final d in drafts) {
                        final name = d.title.text.trim();
                        try {
                          final link = d.link.text.trim();
                          final v = await api.post('/videos', {'project_id': created['id'], 'title': name}) as Map<String, dynamic>;
                          if (link.isNotEmpty) await api.put('/videos/${v['id']}', {'final_video_link': link});
                          if (d.editorId != null) await api.put('/videos/${v['id']}/assignments', {'assignments': [{'employee_id': d.editorId, 'role': 'editor'}]});
                          if (d.stage != 'planning') await api.patch('/videos/${v['id']}/stage', {'stage': d.stage});
                        } catch (e) {
                          problems.add('$name: ${errorText(e)}');
                        }
                      }
                    } else {
                      await api.put('/projects/${row['id']}', body);
                    }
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
    planned.dispose();
    if (problems.isNotEmpty && mounted) showMessage(context, 'Project saved, but some videos failed: ${problems.join('; ')}', error: true);
    if (saved == true) _c.load();
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    if (!await confirmDialog(context, title: 'Delete project?', message: '"${r['name']}" and all its videos will be permanently removed.', confirmLabel: 'Delete', destructive: true) || !mounted) return;
    try {
      await context.read<ApiClient>().delete('/projects/${r['id']}');
      _c.load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  Widget _progress(Map<String, dynamic> r) {
    final total = (r['videos_total'] as int?) ?? 0;
    final done = (r['videos_completed'] as int?) ?? 0;
    final planned = (r['videos_planned'] as int?) ?? 0;
    final denom = planned > 0 ? planned : total;
    return SizedBox(
      width: 160,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$done done · ${total - done} pending · $planned planned', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: denom == 0 ? 0 : (done / denom).clamp(0, 1), minHeight: 6)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      PageHeader(
        title: 'Projects',
        subtitle: 'One workspace per client. Open a project to see its videos.',
        actions: [if (auth.can('projects', 'create')) FilledButton.icon(onPressed: () => _form(), icon: const Icon(Icons.add), label: const Text('New project'))],
      ),
      PagedTable(
        controller: _c,
        emptyMessage: 'No projects yet',
        onRowTap: (r) => context.go('/videos?project=${r['id']}'),
        filters: [
          SizedBox(
            width: 180,
            child: DropdownButtonFormField<String?>(
              initialValue: null,
              decoration: const InputDecoration(labelText: 'Status'),
              items: [const DropdownMenuItem(value: null, child: Text('All')), for (final s in projectStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))],
              onChanged: (v) => _c.setFilter('status', v),
            ),
          ),
        ],
        columns: [
          TableColumn('Project', (r) => Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text((r['client'] as Map?)?['business_name'] as String? ?? '', style: Theme.of(context).textTheme.bodySmall),
              ])),
          TableColumn('Period', (r) => Text('${dateText(r['period_start'])} → ${dateText(r['period_end'])}')),
          TableColumn('Progress', _progress),
          TableColumn('Status', (r) => StatusBadge(r['status'] as String)),
        ],
        mobileTitle: (r) => Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
        mobileSubtitle: (r) => Text('${(r['client'] as Map?)?['business_name'] ?? ''} · ${r['videos_completed'] ?? 0}/${r['videos_planned']} videos'),
        rowActions: (auth.can('projects', 'edit') || auth.can('projects', 'delete'))
            ? (r) => Row(mainAxisSize: MainAxisSize.min, children: [
                  if (auth.can('projects', 'edit')) IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _form(r)),
                  if (auth.can('projects', 'delete')) IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => _delete(r)),
                ])
            : null,
      ),
    ]);
  }
}
