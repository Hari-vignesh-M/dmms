import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/date_field.dart';
import '../../core/widgets/form_dialog.dart';
import '../../core/widgets/month_bar.dart';
import '../../core/widgets/paged_table.dart';
import '../accounts/funding_fields.dart';

class PayrollScreen extends StatelessWidget {
  const PayrollScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Column(children: [
            PageHeader(title: 'Payroll', subtitle: 'Net pay = basic salary + overtime − deductions. Paid payslips are locked.'),
            Align(alignment: Alignment.centerLeft, child: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: 'Monthly payroll'), Tab(text: 'Deductions')])),
          ]),
        ),
        const Expanded(child: TabBarView(children: [_RunTab(), _DeductionsTab()])),
      ]),
    );
  }
}

class _RunTab extends StatefulWidget {
  const _RunTab();

  @override
  State<_RunTab> createState() => _RunTabState();
}

class _RunTabState extends State<_RunTab> with AutomaticKeepAliveClientMixin {
  String _month = MonthBar.current();
  Map<String, dynamic>? _d;
  String? _error;
  bool _busy = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await context.read<ApiClient>().get('/payroll/preview', query: {'month': _month}) as Map<String, dynamic>;
      if (mounted) setState(() { _d = d; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _generate() async {
    setState(() => _busy = true);
    try {
      final r = await context.read<ApiClient>().post('/payroll/generate', {'month': _month}) as Map<String, dynamic>;
      await _load();
      if (mounted) showMessage(context, '${r['generated']} payslip(s) generated${(r['skipped_no_salary'] as num) > 0 ? ' · ${r['skipped_no_salary']} skipped (no salary set)' : ''}');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pay(Map<String, dynamic> row) async {
    final api = context.read<ApiClient>();
    final p = row['payment'] as Map<String, dynamic>;
    final FundingSources funds;
    try {
      funds = await FundingSources.load(api);
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    final ref = TextEditingController();
    final pick = FundingPick(sources: funds);
    DateTime date = DateTime.now();
    final ok = await showFormDialog(
      context,
      title: 'Pay ${(row['employee'] as Map)['full_name']}',
      saveLabel: 'Mark as paid',
      fields: (setS) => [
        Text('${money(row['net_payable'] as num, decimals: true)} for ${DateFormat('MMMM yyyy').format(DateTime.parse('$_month-01'))}. The amount is recalculated when you confirm, so late overtime or deductions are included.'),
        ...fundingFields(funds, pick, setS, methodLabelText: 'Paid by'),
        TextFormField(controller: ref, decoration: const InputDecoration(labelText: 'Transfer reference')),
        DateField(label: 'Paid on', value: date, lastDate: DateTime.now(), onChanged: (d) => setS(() => date = d)),
      ],
      onSave: () => api.patch('/payroll/${p['id']}/pay', {'paid_on': ymd(date), 'transfer_ref': nullIfEmpty(ref.text), ...pick.toBody()}),
    );
    ref.dispose();
    if (ok) {
      _load();
      if (mounted) showMessage(context, 'Salary marked as paid');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final auth = context.watch<AuthProvider>();
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    final d = _d;
    final items = ((d?['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final tot = d?['totals'] as Map<String, dynamic>?;
    return ListView(padding: const EdgeInsets.all(24), children: [
      Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        MonthBar(month: _month, onChanged: (m) { setState(() { _month = m; _d = null; }); _load(); }),
        if (auth.can('payroll', 'create')) FilledButton.icon(onPressed: _busy || d == null ? null : _generate, icon: const Icon(Icons.calculate_outlined), label: Text(_busy ? 'Working…' : 'Generate / refresh payslips')),
      ]),
      const SizedBox(height: 16),
      if (d == null) const LoadingView() else ...[
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 1000 ? 4 : c.maxWidth >= 600 ? 2 : 1;
          final w = (c.maxWidth - (cols - 1) * 16) / cols;
          Widget k(String l, String v, IconData i, {String? hint}) => SizedBox(width: w, child: KpiCard(label: l, value: v, icon: i, hint: hint));
          return Wrap(spacing: 16, runSpacing: 16, children: [
            k('Net payroll', money(tot!['net_payable'] as num), Icons.payments_outlined, hint: '${tot['employees']} employees'),
            k('Overtime', money(tot['overtime'] as num), Icons.more_time),
            k('Deductions', money(tot['deductions'] as num), Icons.remove_circle_outline),
            k('Paid / pending', '${tot['paid']} / ${tot['pending']}', Icons.task_alt_outlined, hint: (tot['missing_salary'] as num) > 0 ? '${tot['missing_salary']} without a salary set' : null),
          ]);
        }),
        const SizedBox(height: 16),
        if (items.isEmpty)
          const AppCard(child: EmptyView(message: 'No employees to pay for this month'))
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: MediaQuery.sizeOf(context).width - 340),
                child: DataTable(
                  columns: const [DataColumn(label: Text('Employee')), DataColumn(label: Text('Basic'), numeric: true), DataColumn(label: Text('Overtime'), numeric: true), DataColumn(label: Text('Deductions'), numeric: true), DataColumn(label: Text('Net pay'), numeric: true), DataColumn(label: Text('Status')), DataColumn(label: Text(''))],
                  rows: [
                    for (final x in items)
                      DataRow(cells: [
                        DataCell(Text((x['employee'] as Map)['full_name'] as String, style: const TextStyle(fontWeight: FontWeight.w600))),
                        DataCell(Text(x['missing_salary'] == true ? '—' : money(x['basic_salary'] as num))),
                        DataCell(Text(money(x['overtime_amount'] as num, decimals: true))),
                        DataCell(Text(money(x['deductions_total'] as num, decimals: true), style: TextStyle(color: (x['deductions_total'] as num) > 0 ? AppColors.danger : null))),
                        DataCell(Text(money(x['net_payable'] as num, decimals: true), style: const TextStyle(fontWeight: FontWeight.w700))),
                        DataCell(_statusOf(x)),
                        DataCell(_actionOf(x, auth)),
                      ]),
                  ],
                ),
              ),
            ),
          ),
      ],
    ]);
  }

  Widget _statusOf(Map<String, dynamic> x) {
    if (x['missing_salary'] == true) return const StatusBadge('rejected', label: 'No salary set');
    final p = x['payment'] as Map<String, dynamic>?;
    if (p == null) return const StatusBadge('under_review', label: 'Not generated');
    return StatusBadge(p['status'] as String);
  }

  Widget _actionOf(Map<String, dynamic> x, AuthProvider auth) {
    final p = x['payment'] as Map<String, dynamic>?;
    if (p == null || p['status'] == 'paid' || x['missing_salary'] == true || !auth.can('payroll', 'approve')) return const SizedBox.shrink();
    return TextButton(onPressed: () => _pay(x), child: const Text('Pay'));
  }
}

class _DeductionsTab extends StatefulWidget {
  const _DeductionsTab();

  @override
  State<_DeductionsTab> createState() => _DeductionsTabState();
}

class _DeductionsTabState extends State<_DeductionsTab> with AutomaticKeepAliveClientMixin {
  String _month = MonthBar.current();
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/payroll/deductions')..filters['month'] = _month;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final api = context.read<ApiClient>();
    List<Map<String, dynamic>> emps;
    try {
      emps = await Lookups(api).employees();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    String? emp;
    String kind = 'advance';
    final amount = TextEditingController(), reason = TextEditingController();
    final ok = await showFormDialog(
      context,
      title: 'Add deduction · ${DateFormat('MMMM yyyy').format(DateTime.parse('$_month-01'))}',
      fields: (setS) => [
        DropdownButtonFormField<String>(initialValue: emp, isExpanded: true, decoration: const InputDecoration(labelText: 'Employee *'), items: [for (final e in emps) DropdownMenuItem(value: e['id'] as String, child: Text(e['full_name'] as String))], onChanged: (v) => emp = v, validator: (v) => v == null ? 'Choose an employee' : null),
        DropdownButtonFormField<String>(initialValue: kind, decoration: const InputDecoration(labelText: 'Type'), items: const [DropdownMenuItem(value: 'advance', child: Text('Advance recovery')), DropdownMenuItem(value: 'leave', child: Text('Leave')), DropdownMenuItem(value: 'other', child: Text('Other'))], onChanged: (v) => kind = v ?? kind),
        TextFormField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount (₹) *'), validator: positiveNumber),
        TextFormField(controller: reason, maxLines: 2, decoration: const InputDecoration(labelText: 'Reason *', helperText: 'Shown to the employee and kept in the audit log'), validator: (v) => requiredText(v, min: 3)),
      ],
      onSave: () => api.post('/payroll/deductions', {'employee_id': emp, 'month': _month, 'kind': kind, 'amount': num.parse(amount.text.trim()), 'reason': reason.text.trim()}),
    );
    amount.dispose();
    reason.dispose();
    if (ok) _c.load();
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    if (!await confirmDialog(context, title: 'Remove deduction?', message: '${money(r['amount'] as num, decimals: true)} for ${(r['employee'] as Map)['full_name']} will be removed from this month.', confirmLabel: 'Remove', destructive: true) || !mounted) return;
    try {
      await context.read<ApiClient>().delete('/payroll/deductions/${r['id']}');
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
      Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        MonthBar(month: _month, onChanged: (m) { setState(() => _month = m); _c.setFilter('month', m); }),
        if (auth.can('payroll', 'create')) FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add deduction')),
      ]),
      const SizedBox(height: 8),
      Text('Permission-allowance deductions are added automatically when a request is approved.', style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 16),
      PagedTable(
        controller: _c,
        showSearch: false,
        emptyMessage: 'No deductions this month',
        columns: [
          TableColumn('Employee', (r) => Text((r['employee'] as Map)['full_name'] as String)),
          TableColumn('Type', (r) => Text(StatusBadge.pretty(r['kind'] as String))),
          TableColumn('Amount', (r) => Text(money(r['amount'] as num, decimals: true), style: const TextStyle(fontWeight: FontWeight.w700))),
          TableColumn('Reason', (r) => SizedBox(width: 340, child: Text((r['reason'] as String?) ?? '—'))),
          TableColumn('Recorded', (r) => Text(dateText(r['created_at']))),
        ],
        mobileTitle: (r) => Text('${(r['employee'] as Map)['full_name']} · ${money(r['amount'] as num, decimals: true)}'),
        mobileSubtitle: (r) => Text('${StatusBadge.pretty(r['kind'] as String)} · ${r['reason'] ?? ''}'),
        rowActions: auth.can('payroll', 'delete') ? (r) => IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => _delete(r)) : null,
      ),
    ]);
  }
}
