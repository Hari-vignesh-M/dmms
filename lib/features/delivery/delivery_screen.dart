import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/paged_table.dart';
import '../videos/stages.dart';

/// 11-segment progress bar: segments up to and including the current stage are filled.
class StageTimeline extends StatelessWidget {
  const StageTimeline(this.stage, {super.key, this.height = 6});
  final String stage;
  final double height;

  @override
  Widget build(BuildContext context) {
    final idx = videoStages.indexOf(stage);
    final color = stageColor(stage);
    final empty = Theme.of(context).colorScheme.outline;
    return Row(children: [
      for (var i = 0; i < videoStages.length; i++)
        Expanded(child: Container(height: height, margin: const EdgeInsets.only(right: 2), decoration: BoxDecoration(color: i <= idx ? color : empty, borderRadius: BorderRadius.circular(3)))),
    ]);
  }
}

class DeliveryScreen extends StatefulWidget {
  const DeliveryScreen({super.key});

  @override
  State<DeliveryScreen> createState() => _DeliveryScreenState();
}

class _DeliveryScreenState extends State<DeliveryScreen> {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/delivery', pageSize: 15)..filters['open'] = '1';
  Map<String, dynamic>? _summary;
  String _view = 'open';
  String? _error;

  ApiClient get _api => context.read<ApiClient>();

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _loadSummary() async {
    try {
      _summary = await _api.get('/delivery/summary') as Map<String, dynamic>;
      _error = null;
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() {});
  }

  void _setView(String v) {
    setState(() => _view = v);
    for (final k in ['open', 'overdue', 'awaiting_client', 'stage']) {
      _c.filters[k] = null;
    }
    switch (v) {
      case 'open':
        _c.filters['open'] = '1';
      case 'overdue':
        _c.filters['overdue'] = '1';
      case 'awaiting':
        _c.filters['awaiting_client'] = '1';
      case 'changes':
        _c.filters['stage'] = 'changes_requested';
      case 'delivered':
        _c.filters['stage'] = 'delivered';
    }
    _c.page = 1;
    _c.load();
  }

  Future<void> _move(Map<String, dynamic> v, String stage) async {
    String? note;
    if (stage == 'changes_requested') {
      final tc = TextEditingController();
      note = await showDialog<String>(
        context: context,
        builder: (dc) => AlertDialog(
          title: const Text('Revision requested'),
          content: SizedBox(width: 420, child: TextField(controller: tc, autofocus: true, maxLines: 3, decoration: const InputDecoration(labelText: 'What did the client ask to change?'))),
          actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(dc, tc.text.trim()), child: const Text('Save'))],
        ),
      );
      tc.dispose();
      if (note == null) return;
    }
    try {
      await _api.patch('/videos/${v['id']}/stage', {'stage': stage, if (note != null && note.isNotEmpty) 'note': note});
      _c.load();
      _loadSummary();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  Future<void> _details(Map<String, dynamic> v) async {
    List<Map<String, dynamic>> revisions = [];
    try {
      revisions = ((await _api.get('/delivery/${v['id']}/revisions')) as List).cast<Map<String, dynamic>>();
    } catch (_) {/* shown as empty */}
    if (!mounted) return;
    final t = Theme.of(context);
    await showDialog<void>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Row(children: [Expanded(child: Text(v['title'] as String)), StatusBadge(v['approval_status'] as String)]),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${(v['client'] as Map?)?['business_name'] ?? ''} · ${(v['project'] as Map?)?['name'] ?? ''}', style: t.textTheme.bodyMedium),
              const SizedBox(height: 14),
              StageTimeline(v['stage'] as String, height: 8),
              const SizedBox(height: 6),
              Text('Stage: ${stageLabel(v['stage'] as String)}', style: t.textTheme.titleSmall?.copyWith(color: stageColor(v['stage'] as String))),
              const SizedBox(height: 16),
              Wrap(spacing: 24, runSpacing: 10, children: [
                _kv(t, 'Cameraman', assignee(v, 'cameraman')),
                _kv(t, 'Editor', assignee(v, 'editor')),
                _kv(t, 'Coordinator', assignee(v, 'coordinator')),
                _kv(t, 'Expected delivery', dateText(v['expected_delivery_date'])),
                _kv(t, 'Actual delivery', dateText(v['delivery_date'])),
                _kv(t, 'Revisions', '${v['revision_count']}'),
              ]),
              const Divider(height: 28),
              Text('Revision details', style: t.textTheme.titleSmall),
              const SizedBox(height: 8),
              if (revisions.isEmpty) Text('No revisions requested', style: t.textTheme.bodySmall),
              for (final r in revisions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${dateTimeText(r['created_at'])} · ${(r['by'] as Map?)?['email'] ?? 'system'}', style: t.textTheme.bodySmall),
                    Text((r['note'] as String?)?.isNotEmpty == true ? r['note'] as String : 'No note recorded'),
                  ]),
                ),
            ]),
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(dc), child: const Text('Close'))],
      ),
    );
  }

  Widget _kv(ThemeData t, String k, String? v) => SizedBox(width: 160, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(k, style: t.textTheme.bodySmall), Text(v == null || v.isEmpty ? '—' : v, style: t.textTheme.titleSmall)]));

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final canMove = auth.can('delivery', 'edit') || auth.can('videos', 'edit');
    final s = _summary;
    final kpis = s == null
        ? <Widget>[]
        : [
            KpiCard(label: 'Pending deliveries', value: '${s['pending']}', icon: Icons.local_shipping_outlined),
            KpiCard(label: 'Overdue', value: '${s['overdue']}', icon: Icons.warning_amber_rounded, hint: 'past expected date'),
            KpiCard(label: 'Due in 7 days', value: '${s['dueThisWeek']}', icon: Icons.event_outlined),
            KpiCard(label: 'Awaiting client', value: '${s['awaitingClient']}', icon: Icons.rate_review_outlined),
            KpiCard(label: 'Changes requested', value: '${s['changesRequested']}', icon: Icons.replay_outlined),
            KpiCard(label: 'Delivered this month', value: '${s['deliveredThisMonth']}', icon: Icons.check_circle_outline),
          ];
    return ListView(padding: const EdgeInsets.all(24), children: [
      const PageHeader(title: 'Delivery tracking', subtitle: 'Every video, who is on it, and where it stands with the client.'),
      if (_error != null) ErrorView(message: _error!, onRetry: _loadSummary),
      if (kpis.isNotEmpty)
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 1200 ? 3 : c.maxWidth >= 700 ? 2 : 1;
          final w = (c.maxWidth - (cols - 1) * 16) / cols;
          return Wrap(spacing: 16, runSpacing: 16, children: [for (final k in kpis) SizedBox(width: w, child: k)]);
        }),
      const SizedBox(height: 20),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in const {'open': 'All open', 'overdue': 'Overdue', 'awaiting': 'Awaiting client', 'changes': 'Changes requested', 'delivered': 'Delivered'}.entries)
          ChoiceChip(label: Text(e.value), selected: _view == e.key, onSelected: (_) => _setView(e.key)),
      ]),
      const SizedBox(height: 16),
      PagedTable(
        controller: _c,
        emptyMessage: 'Nothing in this view',
        onRowTap: _details,
        columns: [
          TableColumn('Video', (r) => Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${(r['client'] as Map?)?['business_name'] ?? ''} · ${(r['project'] as Map?)?['name'] ?? ''}', style: Theme.of(context).textTheme.bodySmall),
              ])),
          TableColumn('Team', (r) => Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Cam: ${assignee(r, 'cameraman') ?? '—'}', style: Theme.of(context).textTheme.bodySmall),
                Text('Edit: ${assignee(r, 'editor') ?? '—'}', style: Theme.of(context).textTheme.bodySmall),
                Text('Coord: ${assignee(r, 'coordinator') ?? '—'}', style: Theme.of(context).textTheme.bodySmall),
              ])),
          TableColumn('Stage', (r) => SizedBox(
                width: 190,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(stageLabel(r['stage'] as String), style: TextStyle(color: stageColor(r['stage'] as String), fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  StageTimeline(r['stage'] as String),
                ]),
              )),
          TableColumn('Expected', (r) => Text(dateText(r['expected_delivery_date']), style: TextStyle(color: isOverdue(r) ? AppColors.danger : null, fontWeight: isOverdue(r) ? FontWeight.w700 : null))),
          TableColumn('Delivered', (r) => Text(dateText(r['delivery_date']))),
          TableColumn('Client approval', (r) => StatusBadge(r['approval_status'] as String)),
          TableColumn('Rev.', (r) => Text('${r['revision_count']}')),
        ],
        mobileTitle: (r) => Text(r['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
        mobileSubtitle: (r) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${(r['client'] as Map?)?['business_name'] ?? ''} · ${stageLabel(r['stage'] as String)}'),
          const SizedBox(height: 4),
          StageTimeline(r['stage'] as String),
        ]),
        rowActions: canMove
            ? (r) => PopupMenuButton<String>(
                  tooltip: 'Update stage',
                  icon: const Icon(Icons.more_vert),
                  onSelected: (s) => _move(r, s),
                  itemBuilder: (_) => [for (final s in videoStages) if (s != r['stage']) PopupMenuItem(value: s, child: Text('Move to ${stageLabel(s)}'))],
                )
            : (r) => const Icon(Icons.chevron_right),
      ),
    ]);
  }
}
