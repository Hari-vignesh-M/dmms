import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/paged_table.dart';
import '../videos/stages.dart';

/// Editing team: per-editor workload cards + the videos assigned to the selected editor.
class EditingScreen extends StatefulWidget {
  const EditingScreen({super.key});

  @override
  State<EditingScreen> createState() => _EditingScreenState();
}

class _EditingScreenState extends State<EditingScreen> {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/videos')..filters['role'] = 'editor';
  List<Map<String, dynamic>> _load = [];
  String? _editor;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadWorkload();
    // Only videos that actually have an editor, unless one is picked.
    _c.filters['employee_id'] = null;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _loadWorkload() async {
    try {
      _load = ((await context.read<ApiClient>().get('/editing/workload')) as List).cast<Map<String, dynamic>>();
      _error = null;
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _pick(String? id) {
    setState(() => _editor = id);
    _c.setFilter('employee_id', id);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListView(padding: const EdgeInsets.all(24), children: [
      const PageHeader(title: 'Video editing', subtitle: 'Who is editing what. Select an editor to see their queue.'),
      if (_loading) const LoadingView() else if (_error != null) ErrorView(message: _error!, onRetry: _loadWorkload) else if (_load.isEmpty) const AppCard(child: EmptyView(message: 'No editors have been assigned to videos yet', icon: Icons.movie_edit)) else
        Wrap(spacing: 14, runSpacing: 14, children: [
          for (final e in _load)
            SizedBox(
              width: 250,
              child: AppCard(
                selected: _editor == e['employee_id'],
                onTap: () => _pick(_editor == e['employee_id'] ? null : e['employee_id'] as String),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    CircleAvatar(radius: 16, backgroundColor: t.colorScheme.primaryContainer, child: Text(initials(e['name'] as String), style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.primary, fontWeight: FontWeight.w700))),
                    const SizedBox(width: 10),
                    Expanded(child: Text(e['name'] as String, style: t.textTheme.titleSmall, overflow: TextOverflow.ellipsis)),
                  ]),
                  const SizedBox(height: 14),
                  Row(children: [
                    _stat(context, '${e['active']}', 'Active'),
                    _stat(context, '${e['overdue']}', 'Overdue', warn: (e['overdue'] as int) > 0),
                    _stat(context, '${e['completed']}', 'Done'),
                    _stat(context, '${e['revisions']}', 'Revisions'),
                  ]),
                ]),
              ),
            ),
        ]),
      const SizedBox(height: 24),
      Text(_editor == null ? 'All videos with an editor' : 'Selected editor\'s videos', style: t.textTheme.titleMedium),
      const SizedBox(height: 12),
      PagedTable(
        controller: _c,
        emptyMessage: 'No videos in this queue',
        onRowTap: (r) => context.go('/videos/${r['id']}'),
        columns: [
          TableColumn('Video', (r) => Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text((r['client'] as Map?)?['business_name'] as String? ?? '', style: t.textTheme.bodySmall),
              ])),
          TableColumn('Editor', (r) => Text(assignee(r, 'editor') ?? '—')),
          TableColumn('Stage', (r) => Text(stageLabel(r['stage'] as String), style: TextStyle(color: stageColor(r['stage'] as String), fontWeight: FontWeight.w700))),
          TableColumn('Deadline', (r) => Text(dateText(r['editing_deadline']), style: TextStyle(color: isOverdue(r) ? const Color(0xFFD32F2F) : null, fontWeight: isOverdue(r) ? FontWeight.w700 : null))),
          TableColumn('Revisions', (r) => Text('${r['revision_count']}')),
          TableColumn('Raw footage', (r) => Icon(r['raw_footage_link'] != null ? Icons.check_circle_outline : Icons.remove, size: 18, color: r['raw_footage_link'] != null ? const Color(0xFF2E7D32) : null)),
        ],
        mobileTitle: (r) => Text(r['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
        mobileSubtitle: (r) => Text('${stageLabel(r['stage'] as String)} · due ${dateText(r['editing_deadline'])}'),
        rowActions: (r) => const Icon(Icons.chevron_right),
      ),
    ]);
  }

  Widget _stat(BuildContext context, String value, String label, {bool warn = false}) => Expanded(
        child: Column(children: [
          Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: warn ? const Color(0xFFD32F2F) : null)),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ]),
      );
}
