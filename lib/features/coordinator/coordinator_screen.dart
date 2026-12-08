import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/date_field.dart';
import '../../core/widgets/paged_table.dart';

class CoordinatorScreen extends StatelessWidget {
  const CoordinatorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Column(children: [
            PageHeader(title: 'Coordinator', subtitle: 'Your clients, follow-ups and what clients have told us.'),
            Align(alignment: Alignment.centerLeft, child: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: 'Clients'), Tab(text: 'Follow-ups'), Tab(text: 'Feedback & revisions')])),
          ]),
        ),
        const Expanded(child: TabBarView(children: [_ClientsTab(), _FollowUpsTab(), _FeedbackTab()])),
      ]),
    );
  }
}

// ───────────────────────── Clients ─────────────────────────
class _ClientsTab extends StatefulWidget {
  const _ClientsTab();

  @override
  State<_ClientsTab> createState() => _ClientsTabState();
}

class _ClientsTabState extends State<_ClientsTab> with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _rows = [];
  bool _all = false, _loading = true;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _rows = ((await context.read<ApiClient>().get('/coordinator/clients', query: {'scope': _all ? 'all' : null})) as List).cast<Map<String, dynamic>>();
      _error = null;
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final auth = context.watch<AuthProvider>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      if (auth.can('coordinator', 'assign'))
        Align(alignment: Alignment.centerLeft, child: SegmentedButton<bool>(segments: const [ButtonSegment(value: false, label: Text('My clients')), ButtonSegment(value: true, label: Text('All clients'))], selected: {_all}, onSelectionChanged: (s) { _all = s.first; _load(); })),
      if (auth.can('coordinator', 'assign')) const SizedBox(height: 16),
      if (_loading) const LoadingView() else if (_error != null) ErrorView(message: _error!, onRetry: _load) else if (_rows.isEmpty)
        AppCard(child: EmptyView(message: _all ? 'No clients yet' : 'No clients are allocated to you yet.\nAsk an admin to add you as coordinator on a client\'s Team tab.', icon: Icons.business_center_outlined))
      else
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 1100 ? 3 : c.maxWidth >= 700 ? 2 : 1;
          final w = (c.maxWidth - (cols - 1) * 16) / cols;
          return Wrap(spacing: 16, runSpacing: 16, children: [for (final r in _rows) SizedBox(width: w, child: _ClientCard(row: r, onChanged: _load))]);
        }),
    ]);
  }
}

class _ClientCard extends StatelessWidget {
  const _ClientCard({required this.row, required this.onChanged});
  final Map<String, dynamic> row;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final auth = context.watch<AuthProvider>();
    final target = row['videos_per_month'] as int;
    final done = row['delivered_this_month'] as int;
    Widget chip(String label, int n, {Color? color}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: (color ?? t.colorScheme.primary).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
          child: Text('$n $label', style: t.textTheme.labelMedium?.copyWith(color: color ?? t.colorScheme.primary, fontWeight: FontWeight.w700)),
        );
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text(row['business_name'] as String, style: t.textTheme.titleMedium, overflow: TextOverflow.ellipsis)), StatusBadge(row['status'] as String)]),
        const SizedBox(height: 14),
        Text('Videos delivered this month: $done / $target', style: t.textTheme.bodySmall),
        const SizedBox(height: 6),
        ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: target == 0 ? 0 : (done / target).clamp(0, 1), minHeight: 7)),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          chip('pending', row['pending'] as int),
          if ((row['overdue'] as int) > 0) chip('overdue', row['overdue'] as int, color: AppColors.danger),
          if ((row['awaiting_client'] as int) > 0) chip('with client', row['awaiting_client'] as int, color: AppColors.info),
          if ((row['revisions_open'] as int) > 0) chip('revisions', row['revisions_open'] as int, color: AppColors.warning),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Icon(Icons.videocam_outlined, size: 16, color: t.colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(row['next_shoot'] == null ? 'No upcoming shoot' : 'Next shoot ${dateText(row['next_shoot'])}', style: t.textTheme.bodySmall),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          Icon(Icons.notifications_active_outlined, size: 16, color: (row['overdue_follow_ups'] as int) > 0 ? AppColors.danger : t.colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text('${row['open_follow_ups']} open follow-ups${(row['overdue_follow_ups'] as int) > 0 ? ' (${row['overdue_follow_ups']} overdue)' : ''}', style: t.textTheme.bodySmall),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          if (auth.can('coordinator', 'create')) TextButton.icon(onPressed: () async { if (await showFollowUpForm(context, clientId: row['client_id'] as String) && context.mounted) onChanged(); }, icon: const Icon(Icons.add_alert_outlined, size: 18), label: const Text('Follow-up')),
          if (auth.can('clients', 'view')) TextButton.icon(onPressed: () => context.go('/clients/${row['client_id']}'), icon: const Icon(Icons.groups_outlined, size: 18), label: const Text('Team & details')),
        ]),
      ]),
    );
  }
}

Future<bool> showFollowUpForm(BuildContext context, {String? clientId}) async {
  final api = context.read<ApiClient>();
  late List<Map<String, dynamic>> clients, emps;
  try {
    final r = await Future.wait([api.get('/clients', query: {'pageSize': 100}), Lookups(api).employees()]);
    clients = ((r[0] as Map)['items'] as List).cast<Map<String, dynamic>>();
    emps = r[1] as List<Map<String, dynamic>>;
  } catch (e) {
    if (context.mounted) showMessage(context, errorText(e), error: true);
    return false;
  }
  if (!context.mounted) return false;
  final me = context.read<AuthProvider>().employeeId;
  String? cid = clientId;
  String? assignee = me;
  DateTime due = DateTime.now().add(const Duration(days: 1));
  final note = TextEditingController();
  final key = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (dc) {
      String? error;
      return StatefulBuilder(
        builder: (dc, setS) => AlertDialog(
          title: const Text('New follow-up'),
          content: SizedBox(
            width: 460,
            child: Form(
              key: key,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  DropdownButtonFormField<String>(initialValue: cid, decoration: const InputDecoration(labelText: 'Client *'), items: [for (final c in clients) DropdownMenuItem(value: c['id'] as String, child: Text(c['business_name'] as String))], onChanged: (v) => cid = v, validator: (v) => v == null ? 'Required' : null),
                  const SizedBox(height: 14),
                  DateField(label: 'Due date', value: due, onChanged: (d) => setS(() => due = d)),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String?>(initialValue: assignee, decoration: const InputDecoration(labelText: 'Assign to'), items: [for (final e in emps) DropdownMenuItem(value: e['id'] as String, child: Text(e['full_name'] as String))], onChanged: (v) => assignee = v),
                  const SizedBox(height: 14),
                  TextFormField(controller: note, maxLines: 3, decoration: const InputDecoration(labelText: 'What needs following up? *'), validator: (v) => (v == null || v.trim().length < 2) ? 'Required' : null),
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
                try {
                  await api.post('/coordinator/follow-ups', {'client_id': cid, 'assigned_to': assignee, 'due_date': ymd(due), 'note': note.text.trim()});
                  if (dc.mounted) Navigator.pop(dc, true);
                } catch (e) {
                  setS(() => error = errorText(e));
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );
    },
  );
  note.dispose();
  return ok ?? false;
}

// ───────────────────────── Follow-ups ─────────────────────────
class _FollowUpsTab extends StatefulWidget {
  const _FollowUpsTab();

  @override
  State<_FollowUpsTab> createState() => _FollowUpsTabState();
}

class _FollowUpsTabState extends State<_FollowUpsTab> with AutomaticKeepAliveClientMixin {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/coordinator/follow-ups')..filters['mine'] = '1';
  bool _done = false, _mine = true;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _apply() {
    _c.filters['status'] = _done ? 'done' : 'open';
    _c.filters['mine'] = _mine ? '1' : null;
    _c.page = 1;
    _c.load();
  }

  Future<void> _complete(Map<String, dynamic> r) async {
    try {
      await context.read<ApiClient>().patch('/coordinator/follow-ups/${r['id']}/done', {});
      _c.load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    if (!await confirmDialog(context, title: 'Delete follow-up?', message: r['note'] as String, confirmLabel: 'Delete', destructive: true) || !mounted) return;
    try {
      await context.read<ApiClient>().delete('/coordinator/follow-ups/${r['id']}');
      _c.load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final auth = context.watch<AuthProvider>();
    final today = ymd(DateTime.now());
    return ListView(padding: const EdgeInsets.all(24), children: [
      Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SegmentedButton<bool>(segments: const [ButtonSegment(value: false, label: Text('Open')), ButtonSegment(value: true, label: Text('Done'))], selected: {_done}, onSelectionChanged: (s) { _done = s.first; _apply(); }),
        FilterChip(label: const Text('Assigned to me'), selected: _mine, onSelected: (v) { _mine = v; _apply(); }),
        if (auth.can('coordinator', 'create')) FilledButton.icon(onPressed: () async { if (await showFollowUpForm(context)) _c.load(); }, icon: const Icon(Icons.add), label: const Text('New follow-up')),
      ]),
      const SizedBox(height: 16),
      PagedTable(
        controller: _c,
        emptyMessage: _done ? 'Nothing completed yet' : 'No open follow-ups',
        columns: [
          TableColumn('Due', (r) => Text(dateText(r['due_date']), style: TextStyle(fontWeight: FontWeight.w700, color: !_done && (r['due_date'] as String).compareTo(today) < 0 ? AppColors.danger : null))),
          TableColumn('Client', (r) => Text((r['client'] as Map?)?['business_name'] as String? ?? '—')),
          TableColumn('Follow up', (r) => SizedBox(width: 320, child: Text(r['note'] as String))),
          TableColumn('Assigned to', (r) => Text((r['assignee'] as Map?)?['full_name'] as String? ?? '—')),
        ],
        mobileTitle: (r) => Text(r['note'] as String),
        mobileSubtitle: (r) => Text('${(r['client'] as Map?)?['business_name'] ?? ''} · due ${dateText(r['due_date'])}'),
        rowActions: (r) => Row(mainAxisSize: MainAxisSize.min, children: [
          if (!_done && auth.can('coordinator', 'edit')) IconButton(tooltip: 'Mark done', icon: const Icon(Icons.check_circle_outline), onPressed: () => _complete(r)),
          if (auth.can('coordinator', 'delete')) IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => _delete(r)),
        ]),
      ),
    ]);
  }
}

// ───────────────────────── Feedback ─────────────────────────
class _FeedbackTab extends StatefulWidget {
  const _FeedbackTab();

  @override
  State<_FeedbackTab> createState() => _FeedbackTabState();
}

class _FeedbackTabState extends State<_FeedbackTab> with AutomaticKeepAliveClientMixin {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/coordinator/feedback');

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final api = context.read<ApiClient>();
    List<Map<String, dynamic>> clients;
    try {
      clients = ((await api.get('/clients', query: {'pageSize': 100}))['items'] as List).cast<Map<String, dynamic>>();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    final canRevise = context.read<AuthProvider>().can('videos', 'edit') || context.read<AuthProvider>().can('delivery', 'edit');
    String? cid, vid;
    bool revision = false;
    List<Map<String, dynamic>> videos = [];
    final text = TextEditingController();
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) {
        String? error;
        return StatefulBuilder(
          builder: (dc, setS) => AlertDialog(
            title: const Text('Log client feedback'),
            content: SizedBox(
              width: 480,
              child: Form(
                key: key,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    DropdownButtonFormField<String>(
                      initialValue: cid,
                      decoration: const InputDecoration(labelText: 'Client *'),
                      items: [for (final c in clients) DropdownMenuItem(value: c['id'] as String, child: Text(c['business_name'] as String))],
                      onChanged: (v) async {
                        setS(() { cid = v; vid = null; videos = []; });
                        try {
                          final res = await api.get('/videos', query: {'client_id': v, 'pageSize': 100}) as Map<String, dynamic>;
                          if (dc.mounted) setS(() => videos = (res['items'] as List).cast<Map<String, dynamic>>());
                        } catch (_) {}
                      },
                      validator: (v) => v == null ? 'Required' : null,
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String?>(
                      key: ValueKey('v-$cid-${videos.length}'),
                      initialValue: vid,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'About video (optional)'),
                      items: [const DropdownMenuItem(value: null, child: Text('— General feedback —')), for (final v in videos) DropdownMenuItem(value: v['id'] as String, child: Text(v['title'] as String, overflow: TextOverflow.ellipsis))],
                      onChanged: (v) => setS(() => vid = v),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(controller: text, maxLines: 4, decoration: const InputDecoration(labelText: 'Feedback *'), validator: (v) => (v == null || v.trim().length < 2) ? 'Required' : null),
                    if (canRevise)
                      CheckboxListTile(contentPadding: EdgeInsets.zero, value: revision, onChanged: vid == null ? null : (v) => setS(() => revision = v ?? false), title: const Text('This is a revision request'), subtitle: const Text('Moves the video to "Changes Requested" and notifies its team')),
                    if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: TextStyle(color: Theme.of(dc).colorScheme.error))),
                  ]),
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (!key.currentState!.validate()) return;
                  try {
                    await api.post('/coordinator/feedback', {'client_id': cid, 'video_id': vid, 'feedback': text.text.trim(), 'is_revision': revision});
                    if (dc.mounted) Navigator.pop(dc, true);
                  } catch (e) {
                    setS(() => error = errorText(e));
                  }
                },
                child: const Text('Save'),
              ),
            ],
          ),
        );
      },
    );
    text.dispose();
    if (ok == true) _c.load();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final auth = context.watch<AuthProvider>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      if (auth.can('coordinator', 'create')) Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add_comment_outlined), label: const Text('Log feedback'))),
      if (auth.can('coordinator', 'create')) const SizedBox(height: 12),
      PagedTable(
        controller: _c,
        emptyMessage: 'No feedback logged yet',
        columns: [
          TableColumn('When', (r) => Text(dateTimeText(r['created_at']))),
          TableColumn('Client', (r) => Text((r['client'] as Map?)?['business_name'] as String? ?? '—')),
          TableColumn('Video', (r) => Text((r['video'] as Map?)?['title'] as String? ?? 'General')),
          TableColumn('Feedback', (r) => SizedBox(width: 320, child: Text(r['feedback'] as String))),
          TableColumn('Type', (r) => StatusBadge((r['is_revision'] as bool) ? 'changes_requested' : 'approved', label: (r['is_revision'] as bool) ? 'Revision' : 'Feedback')),
        ],
        mobileTitle: (r) => Text(r['feedback'] as String, maxLines: 2, overflow: TextOverflow.ellipsis),
        mobileSubtitle: (r) => Text('${(r['client'] as Map?)?['business_name'] ?? ''} · ${dateText(r['created_at'])}${(r['is_revision'] as bool) ? ' · Revision' : ''}'),
      ),
    ]);
  }
}
