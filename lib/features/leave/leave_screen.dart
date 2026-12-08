import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/date_field.dart';
import '../../core/widgets/paged_table.dart';

class LeaveScreen extends StatelessWidget {
  const LeaveScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Column(children: [
            PageHeader(title: 'Leave & Permission', subtitle: 'Casual leave (one day) and hourly permission, with approvals.'),
            Align(alignment: Alignment.centerLeft, child: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: 'Casual leave'), Tab(text: 'Hourly permission')])),
          ]),
        ),
        const Expanded(child: TabBarView(children: [_RequestsTab(permission: false), _RequestsTab(permission: true)])),
      ]),
    );
  }
}

class _RequestsTab extends StatefulWidget {
  const _RequestsTab({required this.permission});
  final bool permission;

  @override
  State<_RequestsTab> createState() => _RequestsTabState();
}

class _RequestsTabState extends State<_RequestsTab> with AutomaticKeepAliveClientMixin {
  late final String _base = widget.permission ? '/leave/permissions' : '/leave/leaves';
  late final PagedController _c = PagedController(context.read<ApiClient>(), _base);
  Map<String, dynamic>? _usage;
  String? _status;

  @override
  bool get wantKeepAlive => true;

  String get _dateKey => widget.permission ? 'request_date' : 'leave_date';

  @override
  void initState() {
    super.initState();
    _loadUsage();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _loadUsage() async {
    if (!widget.permission) return;
    try {
      final u = await context.read<ApiClient>().get('/leave/permissions/usage') as Map<String, dynamic>;
      if (mounted) setState(() => _usage = u);
    } catch (_) {/* the meter is informational; the list still works */}
  }

  void _refresh() {
    _c.load();
    _loadUsage();
  }

  Future<void> _new() async {
    final api = context.read<ApiClient>();
    final maxHours = ((_usage?['max_hours_per_request'] as num?) ?? 1).toDouble();
    DateTime date = DateTime.now();
    double hours = maxHours.clamp(0.5, 8).toDouble();
    final reason = TextEditingController();
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) {
        String? error;
        return StatefulBuilder(
          builder: (dc, setS) => AlertDialog(
            title: Text(widget.permission ? 'Request hourly permission' : 'Request casual leave'),
            content: SizedBox(
              width: 440,
              child: Form(
                key: key,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    DateField(label: widget.permission ? 'Date' : 'Leave date', value: date, firstDate: DateTime.now().subtract(const Duration(days: 7)), lastDate: DateTime.now().add(const Duration(days: 180)), onChanged: (d) => setS(() => date = d)),
                    if (widget.permission) ...[
                      const SizedBox(height: 14),
                      DropdownButtonFormField<double>(
                        initialValue: hours,
                        decoration: InputDecoration(labelText: 'Hours', helperText: 'At most ${maxHours.toString().replaceAll(RegExp(r'\.0$'), '')} hour(s) per request'),
                        items: [for (var h = 0.5; h <= maxHours + 0.001; h += 0.5) DropdownMenuItem(value: h, child: Text('${h.toString().replaceAll(RegExp(r'\.0$'), '')} hour${h == 1 ? '' : 's'}'))],
                        onChanged: (v) => hours = v ?? hours,
                      ),
                    ] else
                      const Padding(padding: EdgeInsets.only(top: 10), child: Align(alignment: Alignment.centerLeft, child: Text('Casual leave is for one day per request.'))),
                    const SizedBox(height: 14),
                    TextFormField(controller: reason, maxLines: 3, maxLength: 300, decoration: const InputDecoration(labelText: 'Reason *'), validator: (v) => (v == null || v.trim().length < 3) ? 'Please give a reason' : null),
                    if (error != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(error!, style: TextStyle(color: Theme.of(dc).colorScheme.error))),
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
                    if (widget.permission) {
                      await api.post(_base, {'request_date': ymd(date), 'hours': hours, 'reason': reason.text.trim()});
                    } else {
                      await api.post(_base, {'leave_date': ymd(date), 'reason': reason.text.trim()});
                    }
                    if (dc.mounted) Navigator.pop(dc, true);
                  } catch (e) {
                    setS(() => error = errorText(e));
                  }
                },
                child: const Text('Submit request'),
              ),
            ],
          ),
        );
      },
    );
    reason.dispose();
    if (ok == true) {
      _refresh();
      if (mounted) showMessage(context, 'Request submitted for approval');
    }
  }

  Future<void> _cancel(Map<String, dynamic> r) async {
    if (!await confirmDialog(context, title: 'Cancel request?', message: 'Your request for ${dateText(r[_dateKey])} will be withdrawn.', confirmLabel: 'Cancel request', destructive: true) || !mounted) return;
    try {
      await context.read<ApiClient>().patch('$_base/${r['id']}/cancel', {});
      _refresh();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  Future<void> _decide(Map<String, dynamic> r, bool approve) async {
    final note = TextEditingController();
    final who = (r['employee'] as Map?)?['full_name'] ?? 'this employee';
    final exceeds = widget.permission && approve && _wouldExceed(r);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(approve ? 'Approve request' : 'Reject request'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$who · ${dateText(r[_dateKey])}${widget.permission ? ' · ${r['hours']}h' : ''}'),
            if (r['reason'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('"${r['reason']}"', style: Theme.of(dc).textTheme.bodySmall)),
            if (exceeds)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.warning.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                child: const Text('This employee has already used the monthly permission allowance if this is approved. A salary deduction under the company rule will be recorded and shown to payroll.'),
              ),
            const SizedBox(height: 14),
            TextField(controller: note, maxLength: 300, maxLines: 2, decoration: InputDecoration(labelText: approve ? 'Note (optional)' : 'Reason for rejecting')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Back')),
          FilledButton(style: approve ? null : FilledButton.styleFrom(backgroundColor: AppColors.danger), onPressed: () => Navigator.pop(dc, true), child: Text(approve ? 'Approve' : 'Reject')),
        ],
      ),
    );
    final text = nullIfEmpty(note.text);
    note.dispose();
    if (ok != true || !mounted) return;
    try {
      final res = await context.read<ApiClient>().patch('$_base/${r['id']}/decision', {'decision': approve ? 'approve' : 'reject', 'note': ?text}) as Map<String, dynamic>;
      _refresh();
      if (!mounted) return;
      final amt = res['deduction_amount'] as num?;
      showMessage(context, approve ? (res['deduction_applied'] == true ? 'Approved. Salary deduction recorded${amt == null ? '' : ' (${money(amt, decimals: true)})'}.' : 'Approved') : 'Rejected');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  /// Best-effort hint using the viewer's own meter; the server makes the real call per employee.
  bool _wouldExceed(Map<String, dynamic> r) {
    final u = _usage;
    if (u == null) return false;
    final mine = r['employee_id'] == context.read<AuthProvider>().employeeId;
    if (!mine) return true; // unknown for others: always warn that the rule may apply
    return (u['used_hours'] as num) + (r['hours'] as num) > (u['allowance_hours'] as num);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final auth = context.watch<AuthProvider>();
    final me = auth.employeeId;
    final team = auth.can('attendance_team', 'view');
    final t = Theme.of(context);
    final u = _usage;

    return ListView(padding: const EdgeInsets.all(24), children: [
      if (widget.permission && u != null) ...[
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Your permission this month', style: t.textTheme.titleSmall),
            const SizedBox(height: 8),
            Text('${u['used_hours']} of ${u['allowance_hours']} hours used · ${u['remaining_hours']} remaining', style: t.textTheme.bodyMedium),
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(minHeight: 8, value: (u['allowance_hours'] as num) == 0 ? 1 : ((u['used_hours'] as num) / (u['allowance_hours'] as num)).clamp(0, 1).toDouble(), color: (u['remaining_hours'] as num) <= 0 ? AppColors.danger : null)),
            const SizedBox(height: 8),
            Text('Permissions beyond the monthly allowance lead to a salary deduction under the company rule.', style: t.textTheme.bodySmall),
          ]),
        ),
        const SizedBox(height: 16),
      ],
      Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        DropdownButton<String?>(
          value: _status,
          hint: const Text('All statuses'),
          items: [const DropdownMenuItem(value: null, child: Text('All statuses')), for (final s in const ['pending', 'approved', 'rejected', 'cancelled']) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))],
          onChanged: (v) { setState(() => _status = v); _c.setFilter('status', v); },
        ),
        if (auth.can('leave', 'create')) FilledButton.icon(onPressed: _new, icon: const Icon(Icons.add), label: Text(widget.permission ? 'Request permission' : 'Request leave')),
      ]),
      const SizedBox(height: 16),
      PagedTable(
        controller: _c,
        showSearch: false,
        emptyMessage: widget.permission ? 'No permission requests' : 'No leave requests',
        columns: [
          if (team) TableColumn('Employee', (r) => Text((r['employee'] as Map?)?['full_name'] as String? ?? '—')),
          TableColumn('Date', (r) => Text(dateText(r[_dateKey]))),
          if (widget.permission) TableColumn('Hours', (r) => Text('${r['hours']}')),
          TableColumn('Reason', (r) => SizedBox(width: 260, child: Text((r['reason'] as String?) ?? '—'))),
          TableColumn('Status', (r) => StatusBadge(r['status'] as String)),
          if (widget.permission) TableColumn('Deduction', (r) => Text(r['deduction_applied'] == true ? 'Applied' : '—')),
          TableColumn('Decision note', (r) => SizedBox(width: 200, child: Text((r['decision_note'] as String?) ?? '—'))),
        ],
        mobileTitle: (r) => Text('${team ? '${(r['employee'] as Map?)?['full_name'] ?? ''} · ' : ''}${dateText(r[_dateKey])}${widget.permission ? ' · ${r['hours']}h' : ''}'),
        mobileSubtitle: (r) => Text('${StatusBadge.pretty(r['status'] as String)} · ${r['reason'] ?? ''}'),
        rowActions: (r) {
          final pending = r['status'] == 'pending';
          final mine = r['employee_id'] == me;
          return Row(mainAxisSize: MainAxisSize.min, children: [
            if (pending && !mine && auth.can('leave', 'approve')) ...[
              IconButton(tooltip: 'Approve', icon: const Icon(Icons.check_circle_outline, color: AppColors.success), onPressed: () => _decide(r, true)),
              IconButton(tooltip: 'Reject', icon: const Icon(Icons.cancel_outlined, color: AppColors.danger), onPressed: () => _decide(r, false)),
            ],
            if (pending && mine) TextButton(onPressed: () => _cancel(r), child: const Text('Cancel')),
          ]);
        },
      ),
    ]);
  }
}
