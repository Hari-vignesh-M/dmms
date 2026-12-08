import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/date_field.dart';
import '../../core/widgets/paged_table.dart';

const campaignStatuses = ['planned', 'active', 'paused', 'completed', 'cancelled'];
const postStatuses = ['planned', 'scheduled', 'published', 'cancelled'];
const platforms = {'instagram': 'Instagram', 'facebook': 'Facebook', 'both': 'Instagram + Facebook'};

String compact(num n) => n >= 1000000 ? '${(n / 1000000).toStringAsFixed(1)}M' : n >= 1000 ? '${(n / 1000).toStringAsFixed(1)}K' : '${n.toInt()}';

class MetaScreen extends StatelessWidget {
  const MetaScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Column(children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 24, 24, 0),
            child: Column(children: [
              PageHeader(title: 'Meta marketing', subtitle: 'Campaigns, content plan and performance for Instagram and Facebook.'),
              Align(alignment: Alignment.centerLeft, child: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: 'Campaigns'), Tab(text: 'Content plan'), Tab(text: 'Performance')])),
            ]),
          ),
          const Expanded(child: TabBarView(children: [_Campaigns(), _Posts(), _Performance()])),
        ]),
      );
}

Future<List<Map<String, dynamic>>> _clients(ApiClient api) async => ((await api.get('/clients', query: {'pageSize': 100}))['items'] as List).cast<Map<String, dynamic>>();

// ───────────────────────── Campaigns ─────────────────────────
class _Campaigns extends StatefulWidget {
  const _Campaigns();

  @override
  State<_Campaigns> createState() => _CampaignsState();
}

class _CampaignsState extends State<_Campaigns> with AutomaticKeepAliveClientMixin {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/meta/campaigns');

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _form([Map<String, dynamic>? row]) async {
    final api = context.read<ApiClient>();
    late List<Map<String, dynamic>> clients, emps;
    try {
      clients = await _clients(api);
      emps = await Lookups(api).employees();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    String t(String k) => row?[k]?.toString() ?? '';
    final ctrl = {
      for (final k in ['name', 'meta_business_ref', 'notes']) k: TextEditingController(text: t(k)),
      for (final k in ['ad_budget', 'reach', 'impressions', 'engagement', 'leads']) k: TextEditingController(text: row == null ? '0' : t(k)),
    };
    String? clientId = row?['client_id'] as String?;
    String? empId = row?['assigned_employee_id'] as String?;
    String status = row?['status'] as String? ?? 'planned';
    DateTime? start = DateTime.tryParse(t('start_date'));
    DateTime? end = DateTime.tryParse(t('end_date'));
    final key = GlobalKey<FormState>();
    String? numOk(String? v) => (v == null || v.trim().isEmpty || double.tryParse(v.trim()) != null) ? null : 'Number';

    final saved = await showDialog<bool>(
      context: context,
      builder: (dc) {
        String? error;
        return StatefulBuilder(builder: (dc, setS) {
          Widget two(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]);
          Widget num(String k, String label) => TextFormField(controller: ctrl[k], keyboardType: TextInputType.number, decoration: InputDecoration(labelText: label), validator: numOk);
          return AlertDialog(
            title: Text(row == null ? 'New campaign' : 'Edit campaign'),
            content: SizedBox(
              width: 640,
              child: Form(
                key: key,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    two(
                      DropdownButtonFormField<String>(initialValue: clientId, isExpanded: true, decoration: const InputDecoration(labelText: 'Client *'), items: [for (final c in clients) DropdownMenuItem(value: c['id'] as String, child: Text(c['business_name'] as String, overflow: TextOverflow.ellipsis))], onChanged: (v) => clientId = v, validator: (v) => v == null ? 'Required' : null),
                      TextFormField(controller: ctrl['name'], decoration: const InputDecoration(labelText: 'Campaign name *'), validator: (v) => (v == null || v.trim().length < 2) ? 'Required' : null),
                    ),
                    const SizedBox(height: 14),
                    two(
                      TextFormField(controller: ctrl['meta_business_ref'], decoration: const InputDecoration(labelText: 'Meta Business account ref', helperText: 'ID or name only — never a password')),
                      DropdownButtonFormField<String?>(initialValue: empId, isExpanded: true, decoration: const InputDecoration(labelText: 'Assigned marketer'), items: [const DropdownMenuItem(value: null, child: Text('— None —')), for (final e in emps) DropdownMenuItem(value: e['id'] as String, child: Text(e['full_name'] as String, overflow: TextOverflow.ellipsis))], onChanged: (v) => empId = v),
                    ),
                    const SizedBox(height: 14),
                    two(DateField(label: 'Start date', value: start, onChanged: (d) => setS(() => start = d)), DateField(label: 'End date', value: end, onChanged: (d) => setS(() => end = d))),
                    const SizedBox(height: 14),
                    two(num('ad_budget', 'Ad budget (₹, client-funded)'), DropdownButtonFormField<String>(initialValue: status, decoration: const InputDecoration(labelText: 'Status'), items: [for (final s in campaignStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))], onChanged: (v) => status = v ?? status)),
                    const SizedBox(height: 14),
                    two(num('reach', 'Reach'), num('impressions', 'Impressions')),
                    const SizedBox(height: 14),
                    two(num('engagement', 'Engagement'), num('leads', 'Leads')),
                    const SizedBox(height: 14),
                    TextFormField(controller: ctrl['notes'], maxLines: 2, decoration: const InputDecoration(labelText: 'Notes')),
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
                  if (start != null && end != null && end!.isBefore(start!)) {
                    setS(() => error = 'End date must be on or after the start date');
                    return;
                  }
                  int i(String k) => double.tryParse(ctrl[k]!.text.trim())?.round() ?? 0;
                  final body = {
                    'client_id': clientId,
                    'name': ctrl['name']!.text.trim(),
                    'meta_business_ref': nullIfEmpty(ctrl['meta_business_ref']!.text),
                    'assigned_employee_id': empId,
                    'start_date': start == null ? null : ymd(start!),
                    'end_date': end == null ? null : ymd(end!),
                    'ad_budget': double.tryParse(ctrl['ad_budget']!.text.trim()) ?? 0,
                    'status': status,
                    'reach': i('reach'),
                    'impressions': i('impressions'),
                    'engagement': i('engagement'),
                    'leads': i('leads'),
                    'notes': nullIfEmpty(ctrl['notes']!.text),
                  };
                  try {
                    row == null ? await api.post('/meta/campaigns', body) : await api.put('/meta/campaigns/${row['id']}', body);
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
    for (final c in ctrl.values) {
      c.dispose();
    }
    if (saved == true) _c.load();
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    if (!await confirmDialog(context, title: 'Delete campaign?', message: '"${r['name']}" will be removed.', confirmLabel: 'Delete', destructive: true) || !mounted) return;
    try {
      await context.read<ApiClient>().delete('/meta/campaigns/${r['id']}');
      _c.load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final auth = context.watch<AuthProvider>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      Container(
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(10)),
        child: const Row(children: [Icon(Icons.info_outline, size: 18), SizedBox(width: 10), Expanded(child: Text('Ad budget is the client\'s own advertising spend. It is tracked separately from agency fees and client payments. Do not store social media passwords anywhere in this system.'))]),
      ),
      Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.end, children: [if (auth.can('meta', 'create')) FilledButton.icon(onPressed: () => _form(), icon: const Icon(Icons.add), label: const Text('New campaign'))]),
      const SizedBox(height: 12),
      PagedTable(
        controller: _c,
        emptyMessage: 'No campaigns yet',
        filters: [
          SizedBox(width: 180, child: DropdownButtonFormField<String?>(initialValue: null, decoration: const InputDecoration(labelText: 'Status'), items: [const DropdownMenuItem(value: null, child: Text('All')), for (final s in campaignStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))], onChanged: (v) => _c.setFilter('status', v))),
        ],
        columns: [
          TableColumn('Campaign', (r) => Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text((r['client'] as Map?)?['business_name'] as String? ?? '', style: Theme.of(context).textTheme.bodySmall),
              ])),
          TableColumn('Marketer', (r) => Text((r['assignee'] as Map?)?['full_name'] as String? ?? '—')),
          TableColumn('Dates', (r) => Text('${dateText(r['start_date'])} → ${dateText(r['end_date'])}')),
          TableColumn('Ad budget', (r) => Text(money(r['ad_budget'] as num?))),
          TableColumn('Reach', (r) => Text(compact((r['reach'] as num?) ?? 0))),
          TableColumn('Leads', (r) => Text('${r['leads'] ?? 0}')),
          TableColumn('Status', (r) => StatusBadge(r['status'] as String)),
        ],
        mobileTitle: (r) => Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
        mobileSubtitle: (r) => Text('${(r['client'] as Map?)?['business_name'] ?? ''} · ${StatusBadge.pretty(r['status'] as String)}'),
        rowActions: (auth.can('meta', 'edit') || auth.can('meta', 'delete'))
            ? (r) => Row(mainAxisSize: MainAxisSize.min, children: [
                  if (auth.can('meta', 'edit')) IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _form(r)),
                  if (auth.can('meta', 'delete')) IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => _delete(r)),
                ])
            : null,
      ),
    ]);
  }
}

// ───────────────────────── Content plan ─────────────────────────
class _Posts extends StatefulWidget {
  const _Posts();

  @override
  State<_Posts> createState() => _PostsState();
}

class _PostsState extends State<_Posts> with AutomaticKeepAliveClientMixin {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/meta/posts');

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _form([Map<String, dynamic>? row]) async {
    final api = context.read<ApiClient>();
    late List<Map<String, dynamic>> clients, emps, campaigns;
    try {
      clients = await _clients(api);
      emps = await Lookups(api).employees();
      campaigns = ((await api.get('/meta/campaigns', query: {'pageSize': 100}))['items'] as List).cast<Map<String, dynamic>>();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    final title = TextEditingController(text: row?['title'] as String? ?? '');
    final caption = TextEditingController(text: row?['caption'] as String? ?? '');
    String? clientId = row?['client_id'] as String?;
    String? campaignId = row?['campaign_id'] as String?;
    String? empId = row?['assigned_employee_id'] as String?;
    String platform = row?['platform'] as String? ?? 'instagram';
    String status = row?['status'] as String? ?? 'planned';
    DateTime day = DateTime.tryParse(row?['planned_date'] as String? ?? '') ?? DateTime.now();
    final key = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (dc) {
        String? error;
        return StatefulBuilder(builder: (dc, setS) {
          final cs = campaigns.where((c) => c['client_id'] == clientId).toList();
          if (campaignId != null && !cs.any((c) => c['id'] == campaignId)) campaignId = null;
          return AlertDialog(
            title: Text(row == null ? 'Plan a post' : 'Edit post'),
            content: SizedBox(
              width: 560,
              child: Form(
                key: key,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    DropdownButtonFormField<String>(initialValue: clientId, isExpanded: true, decoration: const InputDecoration(labelText: 'Client *'), items: [for (final c in clients) DropdownMenuItem(value: c['id'] as String, child: Text(c['business_name'] as String, overflow: TextOverflow.ellipsis))], onChanged: (v) => setS(() => clientId = v), validator: (v) => v == null ? 'Required' : null),
                    const SizedBox(height: 14),
                    TextFormField(controller: title, decoration: const InputDecoration(labelText: 'Post title / idea *'), validator: (v) => (v == null || v.trim().length < 2) ? 'Required' : null),
                    const SizedBox(height: 14),
                    TextFormField(controller: caption, maxLines: 3, decoration: const InputDecoration(labelText: 'Caption')),
                    const SizedBox(height: 14),
                    Row(children: [
                      Expanded(child: DateField(label: 'Planned date', value: day, onChanged: (d) => setS(() => day = d))),
                      const SizedBox(width: 12),
                      Expanded(child: DropdownButtonFormField<String>(initialValue: platform, isExpanded: true, decoration: const InputDecoration(labelText: 'Platform'), items: [for (final e in platforms.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))], onChanged: (v) => platform = v ?? platform)),
                    ]),
                    const SizedBox(height: 14),
                    Row(children: [
                      Expanded(child: DropdownButtonFormField<String?>(key: ValueKey('camp-$clientId'), initialValue: campaignId, isExpanded: true, decoration: const InputDecoration(labelText: 'Campaign'), items: [const DropdownMenuItem(value: null, child: Text('— None —')), for (final c in cs) DropdownMenuItem(value: c['id'] as String, child: Text(c['name'] as String, overflow: TextOverflow.ellipsis))], onChanged: (v) => campaignId = v)),
                      const SizedBox(width: 12),
                      Expanded(child: DropdownButtonFormField<String?>(initialValue: empId, isExpanded: true, decoration: const InputDecoration(labelText: 'Assigned to'), items: [const DropdownMenuItem(value: null, child: Text('— None —')), for (final e in emps) DropdownMenuItem(value: e['id'] as String, child: Text(e['full_name'] as String, overflow: TextOverflow.ellipsis))], onChanged: (v) => empId = v)),
                    ]),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(initialValue: status, decoration: const InputDecoration(labelText: 'Status'), items: [for (final s in postStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))], onChanged: (v) => status = v ?? status),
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
                  final body = {'client_id': clientId, 'campaign_id': campaignId, 'assigned_employee_id': empId, 'platform': platform, 'title': title.text.trim(), 'caption': nullIfEmpty(caption.text), 'planned_date': ymd(day), 'status': status, if (row?['post_url'] != null) 'post_url': row!['post_url']};
                  try {
                    row == null ? await api.post('/meta/posts', body) : await api.put('/meta/posts/${row['id']}', body);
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
    title.dispose();
    caption.dispose();
    if (saved == true) _c.load();
  }

  Future<void> _publish(Map<String, dynamic> r) async {
    final url = TextEditingController(text: r['post_url'] as String? ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Mark as published'),
        content: SizedBox(width: 440, child: TextField(controller: url, decoration: const InputDecoration(labelText: 'Post link (optional)'))),
        actions: [TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text('Publish'))],
      ),
    );
    final link = url.text.trim();
    url.dispose();
    if (ok != true || !mounted) return;
    try {
      await context.read<ApiClient>().patch('/meta/posts/${r['id']}/publish', {'post_url': link.isEmpty ? null : link});
      _c.load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    if (!await confirmDialog(context, title: 'Delete post?', message: r['title'] as String, confirmLabel: 'Delete', destructive: true) || !mounted) return;
    try {
      await context.read<ApiClient>().delete('/meta/posts/${r['id']}');
      _c.load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final auth = context.watch<AuthProvider>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      Align(alignment: Alignment.centerRight, child: auth.can('meta', 'create') ? FilledButton.icon(onPressed: () => _form(), icon: const Icon(Icons.add), label: const Text('Plan a post')) : const SizedBox()),
      const SizedBox(height: 12),
      PagedTable(
        controller: _c,
        emptyMessage: 'No posts planned yet',
        filters: [
          SizedBox(width: 180, child: DropdownButtonFormField<String?>(initialValue: null, decoration: const InputDecoration(labelText: 'Status'), items: [const DropdownMenuItem(value: null, child: Text('All')), for (final s in postStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))], onChanged: (v) => _c.setFilter('status', v))),
          SizedBox(width: 200, child: DropdownButtonFormField<String?>(initialValue: null, decoration: const InputDecoration(labelText: 'Platform'), items: [const DropdownMenuItem(value: null, child: Text('All')), for (final e in platforms.entries) DropdownMenuItem(value: e.key, child: Text(e.value))], onChanged: (v) => _c.setFilter('platform', v))),
        ],
        columns: [
          TableColumn('Date', (r) => Text(dateText(r['planned_date']), style: const TextStyle(fontWeight: FontWeight.w600))),
          TableColumn('Post', (r) => SizedBox(width: 260, child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                Text((r['client'] as Map?)?['business_name'] as String? ?? '', style: Theme.of(context).textTheme.bodySmall),
              ]))),
          TableColumn('Platform', (r) => Text(platforms[r['platform']] ?? '')),
          TableColumn('Assigned', (r) => Text((r['assignee'] as Map?)?['full_name'] as String? ?? '—')),
          TableColumn('Status', (r) => StatusBadge(r['status'] as String)),
        ],
        mobileTitle: (r) => Text(r['title'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
        mobileSubtitle: (r) => Text('${dateText(r['planned_date'])} · ${(r['client'] as Map?)?['business_name'] ?? ''} · ${StatusBadge.pretty(r['status'] as String)}'),
        rowActions: (r) => Row(mainAxisSize: MainAxisSize.min, children: [
          if (auth.can('meta', 'edit') && r['status'] != 'published' && r['status'] != 'cancelled') IconButton(tooltip: 'Mark published', icon: const Icon(Icons.rocket_launch_outlined, size: 20), onPressed: () => _publish(r)),
          if (auth.can('meta', 'edit')) IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _form(r)),
          if (auth.can('meta', 'delete')) IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => _delete(r)),
        ]),
      ),
    ]);
  }
}

// ───────────────────────── Performance ─────────────────────────
class _Performance extends StatefulWidget {
  const _Performance();

  @override
  State<_Performance> createState() => _PerformanceState();
}

class _PerformanceState extends State<_Performance> with AutomaticKeepAliveClientMixin {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String? _clientId;
  List<Map<String, dynamic>> _clientList = [];
  Map<String, dynamic>? _s;
  String? _error;
  bool _loading = true;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _clients(context.read<ApiClient>()).then((c) {
      if (mounted) setState(() => _clientList = c);
    }).catchError((_) {/* the client filter is optional */});
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _s = await context.read<ApiClient>().get('/meta/summary', query: {'month': '${_month.year}-${_month.month.toString().padLeft(2, '0')}', 'client_id': _clientId}) as Map<String, dynamic>;
      _error = null;
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = Theme.of(context);
    final s = _s;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return ListView(padding: const EdgeInsets.all(24), children: [
      Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        IconButton(tooltip: 'Previous month', icon: const Icon(Icons.chevron_left), onPressed: () { _month = DateTime(_month.year, _month.month - 1); _load(); }),
        Text('${months[_month.month - 1]} ${_month.year}', style: t.textTheme.titleMedium),
        IconButton(tooltip: 'Next month', icon: const Icon(Icons.chevron_right), onPressed: () { _month = DateTime(_month.year, _month.month + 1); _load(); }),
        SizedBox(width: 240, child: DropdownButtonFormField<String?>(initialValue: _clientId, isExpanded: true, decoration: const InputDecoration(labelText: 'Client'), items: [const DropdownMenuItem(value: null, child: Text('All clients')), for (final c in _clientList) DropdownMenuItem(value: c['id'] as String, child: Text(c['business_name'] as String, overflow: TextOverflow.ellipsis))], onChanged: (v) { _clientId = v; _load(); })),
      ]),
      const SizedBox(height: 16),
      if (_loading && s == null) const LoadingView() else if (_error != null) ErrorView(message: _error!, onRetry: _load) else if (s != null) ...[
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 1200 ? 4 : c.maxWidth >= 700 ? 2 : 1;
          final w = (c.maxWidth - (cols - 1) * 16) / cols;
          final cards = [
            KpiCard(label: 'Reach', value: compact(s['reach'] as num), icon: Icons.public),
            KpiCard(label: 'Impressions', value: compact(s['impressions'] as num), icon: Icons.visibility_outlined),
            KpiCard(label: 'Engagement', value: compact(s['engagement'] as num), icon: Icons.favorite_border, hint: '${s['engagementRate']}% of impressions'),
            KpiCard(label: 'Leads', value: '${s['leads']}', icon: Icons.person_search_outlined),
            KpiCard(label: 'Ad budget (client-funded)', value: money(s['adBudget'] as num), icon: Icons.campaign_outlined),
            KpiCard(label: 'Active campaigns', value: '${s['activeCampaigns']}', icon: Icons.bolt_outlined, hint: 'of ${s['campaigns']} total'),
            KpiCard(label: 'Posts published', value: '${s['postsPublished']}', icon: Icons.check_circle_outline, hint: 'of ${s['postsPlanned']} planned this month'),
          ];
          return Wrap(spacing: 16, runSpacing: 16, children: [for (final k in cards) SizedBox(width: w, child: k)]);
        }),
        const SizedBox(height: 20),
        if ((s['byCampaign'] as List).isNotEmpty)
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Reach by campaign', style: t.textTheme.titleMedium),
              const SizedBox(height: 18),
              SizedBox(
                height: 240,
                child: BarChart(BarChartData(
                  gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: t.colorScheme.outline, strokeWidth: 1)),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 44, getTitlesWidget: (v, m) => Text(compact(v), style: t.textTheme.labelSmall))),
                    bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 34, getTitlesWidget: (v, m) {
                      final l = s['byCampaign'] as List;
                      final i = v.toInt();
                      if (i < 0 || i >= l.length) return const SizedBox();
                      final n = l[i]['name'] as String;
                      return Padding(padding: const EdgeInsets.only(top: 8), child: Text(n.length > 12 ? '${n.substring(0, 11)}…' : n, style: t.textTheme.labelSmall));
                    })),
                  ),
                  barGroups: [
                    for (var i = 0; i < (s['byCampaign'] as List).length; i++)
                      BarChartGroupData(x: i, barRods: [BarChartRodData(toY: ((s['byCampaign'] as List)[i]['value'] as num).toDouble(), width: 24, color: i.isEven ? AppColors.primary : AppColors.secondary, borderRadius: const BorderRadius.vertical(top: Radius.circular(6)))]),
                  ],
                )),
              ),
            ]),
          )
        else
          const AppCard(child: EmptyView(message: 'No campaign results recorded yet. Add reach and impressions on a campaign to see charts.', icon: Icons.bar_chart)),
      ],
    ]);
  }
}
