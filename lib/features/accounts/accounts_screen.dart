import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/date_field.dart';
import '../../core/widgets/form_dialog.dart';
import '../../core/widgets/month_bar.dart';
import '../../core/widgets/paged_table.dart';
import 'funding_fields.dart';

class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final bank = context.watch<AuthProvider>().can('finance_bank', 'view');
    final tabs = <(String, Widget)>[
      ('Overview', const _OverviewTab()),
      ('Invoices & payments', const _InvoicesTab()),
      ('Income & expenses', const _LedgerTab()),
      ('Cash in hand', const _CashTab()),
      if (bank) ('Bank accounts', const _BankTab()),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Column(children: [
            const PageHeader(title: 'Accounts', subtitle: 'Invoices, client payments, income and expenses.'),
            Align(alignment: Alignment.centerLeft, child: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final t in tabs) Tab(text: t.$1)])),
          ]),
        ),
        Expanded(child: TabBarView(children: [for (final t in tabs) t.$2])),
      ]),
    );
  }
}

// ───────────────────────── Overview ─────────────────────────
class _OverviewTab extends StatefulWidget {
  const _OverviewTab();

  @override
  State<_OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<_OverviewTab> {
  String _month = MonthBar.current();
  Map<String, dynamic>? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await context.read<ApiClient>().get('/accounts/summary', query: {'month': _month}) as Map<String, dynamic>;
      if (mounted) setState(() { _d = d; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    final d = _d;
    if (d == null) return const LoadingView();
    final trend = (d['trend'] as List).cast<Map<String, dynamic>>();
    final peak = trend.fold<double>(1, (m, x) => [m, (x['income'] as num).toDouble(), (x['expenses'] as num).toDouble()].reduce((a, b) => a > b ? a : b));
    final top = (d['top_pending_clients'] as List).cast<Map<String, dynamic>>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      Align(alignment: Alignment.centerRight, child: MonthBar(month: _month, onChanged: (m) { setState(() { _month = m; _d = null; }); _load(); })),
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 1000 ? 4 : c.maxWidth >= 600 ? 2 : 1;
        final w = (c.maxWidth - (cols - 1) * 16) / cols;
        Widget k(String l, String v, IconData i, {String? hint}) => SizedBox(width: w, child: KpiCard(label: l, value: v, icon: i, hint: hint));
        return Wrap(spacing: 16, runSpacing: 16, children: [
          k('Income', money(d['income'] as num), Icons.south_west, hint: 'this month'),
          k('Expenses', money(d['expenses'] as num), Icons.north_east, hint: 'incl. salaries'),
          k('Net', money(d['net'] as num), Icons.account_balance_wallet_outlined),
          k('Outstanding', money(d['outstanding'] as num), Icons.hourglass_bottom, hint: '${d['overdue_count']} overdue · ${money(d['overdue_amount'] as num)}'),
          k('Cash in hand', money(d['cash_balance'] as num?), Icons.payments_outlined, hint: 'right now'),
          k('Bank balance', money(d['bank_balance_total'] as num?), Icons.account_balance_outlined, hint: 'all active accounts, right now'),
        ]);
      }),
      const SizedBox(height: 20),
      LayoutBuilder(builder: (context, c) {
        final trendCard = AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Last 6 months', style: t.textTheme.titleMedium),
            const SizedBox(height: 12),
            for (final x in trend)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(DateFormat('MMM yyyy').format(DateTime.parse('${x['month']}-01')), style: t.textTheme.labelLarge),
                  const SizedBox(height: 4),
                  Row(children: [Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(minHeight: 8, value: (x['income'] as num) / peak, color: AppColors.success))), const SizedBox(width: 10), SizedBox(width: 90, child: Text(money(x['income'] as num), style: t.textTheme.bodySmall))]),
                  const SizedBox(height: 3),
                  Row(children: [Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(minHeight: 8, value: (x['expenses'] as num) / peak, color: AppColors.danger))), const SizedBox(width: 10), SizedBox(width: 90, child: Text(money(x['expenses'] as num), style: t.textTheme.bodySmall))]),
                ]),
              ),
            Row(children: [Container(width: 10, height: 10, color: AppColors.success), const SizedBox(width: 6), const Text('Income'), const SizedBox(width: 16), Container(width: 10, height: 10, color: AppColors.danger), const SizedBox(width: 6), const Text('Expenses')]),
          ]),
        );
        final pendingCard = AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Clients with the most pending', style: t.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (top.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('Nothing outstanding. 🎉')),
            for (final x in top) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(x['name'] as String), trailing: Text(money(x['value'] as num), style: t.textTheme.titleSmall)),
          ]),
        );
        return c.maxWidth >= 900 ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: trendCard), const SizedBox(width: 16), Expanded(child: pendingCard)]) : Column(children: [trendCard, const SizedBox(height: 16), pendingCard]);
      }),
    ]);
  }
}

// ───────────────────────── Invoices ─────────────────────────
class _InvoicesTab extends StatefulWidget {
  const _InvoicesTab();

  @override
  State<_InvoicesTab> createState() => _InvoicesTabState();
}

class _InvoicesTabState extends State<_InvoicesTab> {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/accounts/invoices');
  String? _status;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final api = context.read<ApiClient>();
    List<Map<String, dynamic>> clients;
    try {
      clients = ((await api.get('/clients', query: {'pageSize': 100}))['items'] as List).cast<Map<String, dynamic>>();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    String? cid;
    final pkg = TextEditingController(), total = TextEditingController();
    DateTime date = DateTime.now();
    DateTime? due = DateTime.now().add(const Duration(days: 7));
    final ok = await showFormDialog(
      context,
      title: 'New invoice',
      saveLabel: 'Create invoice',
      fields: (setS) => [
        DropdownButtonFormField<String>(initialValue: cid, isExpanded: true, decoration: const InputDecoration(labelText: 'Client *'), items: [for (final c in clients) DropdownMenuItem(value: c['id'] as String, child: Text(c['business_name'] as String))], onChanged: (v) {
          final c = clients.firstWhere((x) => x['id'] == v);
          setS(() { cid = v; pkg.text = '${c['monthly_package_amount'] ?? ''}'; total.text = '${c['monthly_package_amount'] ?? ''}'; });
        }, validator: (v) => v == null ? 'Choose a client' : null),
        Row(children: [
          Expanded(child: TextFormField(controller: pkg, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Package amount (₹)'), validator: optionalNumber)),
          const SizedBox(width: 12),
          Expanded(child: TextFormField(controller: total, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Invoice total (₹) *'), validator: positiveNumber)),
        ]),
        Row(children: [
          Expanded(child: DateField(label: 'Invoice date', value: date, onChanged: (d) => setS(() => date = d))),
          const SizedBox(width: 12),
          Expanded(child: DateField(label: 'Due date', value: due, firstDate: date, onChanged: (d) => setS(() => due = d))),
        ]),
      ],
      onSave: () => api.post('/accounts/invoices', {'client_id': cid, 'package_amount': num.tryParse(pkg.text.trim()) ?? 0, 'total_amount': num.parse(total.text.trim()), 'invoice_date': ymd(date), 'due_date': due == null ? null : ymd(due!)}),
    );
    pkg.dispose();
    total.dispose();
    if (ok) _c.load();
  }

  Future<void> _pay(Map<String, dynamic> inv, {bool refund = false}) async {
    final api = context.read<ApiClient>();
    final FundingSources funds;
    try {
      funds = await FundingSources.load(api);
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    final amount = TextEditingController(text: refund ? '' : '${inv['balance']}');
    final ref = TextEditingController();
    String kind = refund ? 'refund' : 'payment';
    final pick = FundingPick(sources: funds);
    DateTime date = DateTime.now();
    final ok = await showFormDialog(
      context,
      title: '${refund ? 'Refund' : 'Record payment'} · ${inv['invoice_number']}',
      fields: (setS) => [
        Text('Total ${money(inv['total_amount'] as num, decimals: true)} · paid ${money(inv['paid'] as num, decimals: true)} · balance ${money(inv['balance'] as num, decimals: true)}'),
        if (!refund) DropdownButtonFormField<String>(initialValue: kind, decoration: const InputDecoration(labelText: 'Type'), items: const [DropdownMenuItem(value: 'payment', child: Text('Payment')), DropdownMenuItem(value: 'advance', child: Text('Advance'))], onChanged: (v) => kind = v ?? kind),
        TextFormField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount (₹) *'), validator: positiveNumber),
        ...fundingFields(funds, pick, setS, methodLabelText: refund ? 'Refunded by' : 'Received by'),
        TextFormField(controller: ref, decoration: const InputDecoration(labelText: 'Transaction reference')),
        DateField(label: 'Date', value: date, lastDate: DateTime.now(), onChanged: (d) => setS(() => date = d)),
      ],
      onSave: () => api.post('/accounts/invoices/${inv['id']}/payments', {'amount': num.parse(amount.text.trim()), 'kind': kind, ...pick.toBody(), 'transaction_ref': nullIfEmpty(ref.text), 'paid_on': ymd(date)}),
    );
    amount.dispose();
    ref.dispose();
    if (ok) _c.load();
  }

  Future<void> _editInvoice(Map<String, dynamic> inv) async {
    final api = context.read<ApiClient>();
    final total = TextEditingController(text: '${inv['total_amount']}');
    DateTime? due = DateTime.tryParse(inv['due_date'] as String? ?? '');
    final ok = await showFormDialog(
      context,
      title: 'Edit ${inv['invoice_number']}',
      fields: (setS) => [
        TextFormField(controller: total, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Invoice total (₹) *'), validator: positiveNumber),
        DateField(label: 'Due date', value: due, onChanged: (d) => setS(() => due = d)),
      ],
      onSave: () => api.put('/accounts/invoices/${inv['id']}', {'total_amount': num.parse(total.text.trim()), 'due_date': due == null ? null : ymd(due!)}),
    );
    total.dispose();
    if (ok) _c.load();
  }

  Future<void> _cancel(Map<String, dynamic> inv) async {
    if (!await confirmDialog(context, title: 'Cancel invoice?', message: '${inv['invoice_number']} will be marked cancelled and removed from the pending balance.', confirmLabel: 'Cancel invoice', destructive: true) || !mounted) return;
    try {
      await context.read<ApiClient>().patch('/accounts/invoices/${inv['id']}/cancel', {});
      _c.load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  void _payments(Map<String, dynamic> inv) {
    final p = (inv['payments'] as List).cast<Map<String, dynamic>>();
    showDialog<void>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text('${inv['invoice_number']} · payments'),
        content: SizedBox(
          width: 460,
          child: p.isEmpty
              ? const Text('No payments recorded yet.')
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final x in p) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('${StatusBadge.pretty(x['kind'] as String)} · ${money(x['amount'] as num, decimals: true)}', style: TextStyle(color: x['kind'] == 'refund' ? AppColors.danger : null)), subtitle: Text('${dateText(x['paid_on'])} · ${StatusBadge.pretty(x['method'] as String)}${x['transaction_ref'] == null ? '' : ' · ${x['transaction_ref']}'}')),
                ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Close'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final today = ymd(DateTime.now());
    return ListView(padding: const EdgeInsets.all(24), children: [
      Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (auth.can('accounts', 'create')) FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add), label: const Text('New invoice')),
      ]),
      const SizedBox(height: 16),
      PagedTable(
        controller: _c,
        emptyMessage: 'No invoices yet',
        filters: [
          DropdownButton<String?>(value: _status, hint: const Text('All statuses'), items: [const DropdownMenuItem(value: null, child: Text('All statuses')), for (final s in const ['pending', 'partial', 'paid', 'overdue', 'cancelled']) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))], onChanged: (v) { setState(() => _status = v); _c.setFilter('status', v); }),
        ],
        columns: [
          TableColumn('Invoice', (r) => Text(r['invoice_number'] as String, style: const TextStyle(fontWeight: FontWeight.w700))),
          TableColumn('Client', (r) => Text((r['client'] as Map?)?['business_name'] as String? ?? '—')),
          TableColumn('Date', (r) => Text(dateText(r['invoice_date']))),
          TableColumn('Due', (r) => Text(dateText(r['due_date']), style: TextStyle(color: r['status'] == 'overdue' ? AppColors.danger : null, fontWeight: r['status'] == 'overdue' ? FontWeight.w700 : null))),
          TableColumn('Total', (r) => Text(money(r['total_amount'] as num))),
          TableColumn('Paid', (r) => Text(money(r['paid'] as num))),
          TableColumn('Balance', (r) => Text(money(r['balance'] as num), style: const TextStyle(fontWeight: FontWeight.w700))),
          TableColumn('Status', (r) => StatusBadge(((r['status'] == 'pending' || r['status'] == 'partial') && r['due_date'] != null && (r['due_date'] as String).compareTo(today) < 0) ? 'overdue' : r['status'] as String)),
        ],
        mobileTitle: (r) => Text('${r['invoice_number']} · ${(r['client'] as Map?)?['business_name'] ?? ''}'),
        mobileSubtitle: (r) => Text('Balance ${money(r['balance'] as num)} · ${StatusBadge.pretty(r['status'] as String)}'),
        onRowTap: _payments,
        rowActions: (r) {
          final open = r['status'] != 'cancelled';
          return PopupMenuButton<String>(
            tooltip: 'Actions',
            onSelected: (v) {
              switch (v) {
                case 'pay': _pay(r);
                case 'refund': _pay(r, refund: true);
                case 'edit': _editInvoice(r);
                case 'cancel': _cancel(r);
                case 'view': _payments(r);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'view', child: Text('View payments')),
              if (open && (r['balance'] as num) > 0 && auth.can('accounts', 'create')) const PopupMenuItem(value: 'pay', child: Text('Record payment')),
              if (open && (r['paid'] as num) > 0 && auth.can('accounts', 'create')) const PopupMenuItem(value: 'refund', child: Text('Refund')),
              if (open && auth.can('accounts', 'edit')) const PopupMenuItem(value: 'edit', child: Text('Edit')),
              if (open && (r['paid'] as num) == 0 && auth.can('accounts', 'edit')) const PopupMenuItem(value: 'cancel', child: Text('Cancel invoice')),
            ],
          );
        },
      ),
    ]);
  }
}

// ───────────────────────── Ledger ─────────────────────────
class _LedgerTab extends StatefulWidget {
  const _LedgerTab();

  @override
  State<_LedgerTab> createState() => _LedgerTabState();
}

class _LedgerTabState extends State<_LedgerTab> {
  String _month = MonthBar.current();
  String? _dir;
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/accounts/transactions')..filters['month'] = _month;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final api = context.read<ApiClient>();
    final FundingSources funds;
    try {
      funds = await FundingSources.load(api);
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    final desc = TextEditingController(), amount = TextEditingController(), ref = TextEditingController();
    String dir = 'debit', party = 'vendor';
    final pick = FundingPick(method: 'cash', sources: funds);
    DateTime date = DateTime.now();
    final ok = await showFormDialog(
      context,
      title: 'Add income / expense',
      fields: (setS) => [
        SegmentedButton<String>(segments: const [ButtonSegment(value: 'debit', label: Text('Expense')), ButtonSegment(value: 'credit', label: Text('Income'))], selected: {dir}, onSelectionChanged: (s) => setS(() => dir = s.first)),
        TextFormField(controller: desc, decoration: const InputDecoration(labelText: 'Description *'), validator: (v) => requiredText(v, min: 3)),
        TextFormField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount (₹) *'), validator: positiveNumber),
        DropdownButtonFormField<String>(initialValue: party, decoration: const InputDecoration(labelText: 'Party'), items: const [DropdownMenuItem(value: 'vendor', child: Text('Vendor')), DropdownMenuItem(value: 'client', child: Text('Client')), DropdownMenuItem(value: 'employee', child: Text('Employee')), DropdownMenuItem(value: 'other', child: Text('Other'))], onChanged: (v) => party = v ?? party),
        ...fundingFields(funds, pick, setS, methodLabelText: dir == 'debit' ? 'Paid by' : 'Received by'),
        TextFormField(controller: ref, decoration: const InputDecoration(labelText: 'Reference')),
        DateField(label: 'Date', value: date, lastDate: DateTime.now(), onChanged: (d) => setS(() => date = d)),
      ],
      onSave: () => api.post('/accounts/transactions', {'direction': dir, 'amount': num.parse(amount.text.trim()), 'description': desc.text.trim(), 'party_type': party, ...pick.toBody(), 'transaction_ref': nullIfEmpty(ref.text), 'txn_date': ymd(date)}),
    );
    desc.dispose();
    amount.dispose();
    ref.dispose();
    if (ok) _c.load();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        MonthBar(month: _month, onChanged: (m) { setState(() => _month = m); _c.setFilter('month', m); }),
        SegmentedButton<String?>(segments: const [ButtonSegment(value: null, label: Text('All')), ButtonSegment(value: 'credit', label: Text('Income')), ButtonSegment(value: 'debit', label: Text('Expenses'))], selected: {_dir}, onSelectionChanged: (s) { setState(() => _dir = s.first); _c.setFilter('direction', s.first); }),
        if (auth.can('accounts', 'create')) FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add entry')),
      ]),
      const SizedBox(height: 16),
      PagedTable(
        controller: _c,
        emptyMessage: 'No entries this month',
        columns: [
          TableColumn('Date', (r) => Text(dateText(r['txn_date']))),
          TableColumn('Description', (r) => SizedBox(width: 320, child: Text(r['description'] as String))),
          TableColumn('Paid via', (r) {
            final bank = r['bank'] as Map?;
            return Text(bank == null ? methodLabel(r['method'] as String) : '${methodLabel(r['method'] as String)} · ${bank['bank_name']}');
          }),
          TableColumn('Reference', (r) => Text((r['transaction_ref'] as String?) ?? '—')),
          TableColumn('Amount', (r) {
            final credit = r['direction'] == 'credit';
            return Text('${credit ? '+' : '−'}${money(r['amount'] as num, decimals: true)}', style: TextStyle(fontWeight: FontWeight.w700, color: credit ? AppColors.success : AppColors.danger));
          }),
        ],
        mobileTitle: (r) => Text(r['description'] as String),
        mobileSubtitle: (r) => Text('${dateText(r['txn_date'])} · ${r['direction'] == 'credit' ? '+' : '−'}${money(r['amount'] as num, decimals: true)}'),
      ),
    ]);
  }
}

// ───────────────────────── Cash in hand ─────────────────────────
/// Cash the business holds. The owner adds cash here ("owner gave ₹3000"); every income or expense
/// entered with the Cash method then raises or lowers this balance automatically.
class _CashTab extends StatefulWidget {
  const _CashTab();

  @override
  State<_CashTab> createState() => _CashTabState();
}

class _CashTabState extends State<_CashTab> {
  Map<String, dynamic>? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await context.read<ApiClient>().get('/accounts/cash') as Map<String, dynamic>;
      if (mounted) setState(() { _d = d; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _entry({required bool add}) async {
    final api = context.read<ApiClient>();
    final amount = TextEditingController(), note = TextEditingController();
    DateTime date = DateTime.now();
    final ok = await showFormDialog(
      context,
      title: add ? 'Add cash in hand' : 'Take cash out',
      saveLabel: add ? 'Add cash' : 'Take out',
      fields: (setS) => [
        Text(add ? 'Use this when the owner or someone hands cash to the business. Current cash in hand: ${money(_d?['balance'] as num?, decimals: true)}.' : 'Use this when cash leaves the till without being an expense, for example depositing it in the bank. Current cash in hand: ${money(_d?['balance'] as num?, decimals: true)}.'),
        TextFormField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount (₹) *'), validator: positiveNumber),
        TextFormField(controller: note, decoration: InputDecoration(labelText: add ? 'Given by / note' : 'Reason / note', hintText: add ? 'e.g. Owner' : 'e.g. Deposited in HDFC')),
        DateField(label: 'Date', value: date, lastDate: DateTime.now(), onChanged: (d) => setS(() => date = d)),
      ],
      onSave: () => api.post('/accounts/cash', {'kind': add ? 'add' : 'withdraw', 'amount': num.parse(amount.text.trim()), 'note': nullIfEmpty(note.text), 'entry_date': ymd(date)}),
    );
    amount.dispose();
    note.dispose();
    if (ok) {
      _load();
      if (mounted) showMessage(context, add ? 'Cash added' : 'Cash taken out');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final canAdd = context.watch<AuthProvider>().can('accounts', 'create');
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    final d = _d;
    if (d == null) return const LoadingView();
    final items = (d['items'] as List).cast<Map<String, dynamic>>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      AppCard(
        child: Wrap(spacing: 24, runSpacing: 16, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Cash in hand', style: t.textTheme.bodySmall),
            Text(money(d['balance'] as num, decimals: true), style: t.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
            Text('Cash received − cash spent, plus cash added by the owner', style: t.textTheme.bodySmall),
          ]),
          if (canAdd) FilledButton.icon(onPressed: () => _entry(add: true), icon: const Icon(Icons.add), label: const Text('Add cash')),
          if (canAdd) OutlinedButton.icon(onPressed: () => _entry(add: false), icon: const Icon(Icons.remove), label: const Text('Take cash out')),
        ]),
      ),
      const SizedBox(height: 16),
      Text('Cash book', style: t.textTheme.titleMedium),
      const SizedBox(height: 8),
      if (items.isEmpty)
        const AppCard(child: EmptyView(message: 'No cash entries yet. Add the cash the owner has given.', icon: Icons.payments_outlined))
      else
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              Builder(builder: (_) {
                final x = items[i];
                final credit = x['direction'] == 'credit';
                return ListTile(
                  leading: Icon(credit ? Icons.south_west : Icons.north_east, color: credit ? AppColors.success : AppColors.danger),
                  title: Text(x['description'] as String),
                  subtitle: Text('${dateText(x['entry_date'])} · ${x['source'] == 'owner' ? 'Cash added / taken out' : 'Income or expense in cash'}'),
                  trailing: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('${credit ? '+' : '−'}${money(x['amount'] as num, decimals: true)}', style: TextStyle(fontWeight: FontWeight.w700, color: credit ? AppColors.success : AppColors.danger)),
                    Text('Balance ${money(x['balance_after'] as num, decimals: true)}', style: t.textTheme.labelSmall),
                  ]),
                );
              }),
            ],
          ]),
        ),
    ]);
  }
}

// ───────────────────────── Bank accounts ─────────────────────────
class _BankTab extends StatefulWidget {
  const _BankTab();

  @override
  State<_BankTab> createState() => _BankTabState();
}

class _BankTabState extends State<_BankTab> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _rows = ((await context.read<ApiClient>().get('/accounts/bank-accounts')) as List).cast<Map<String, dynamic>>();
      _error = null;
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _add() async {
    final api = context.read<ApiClient>();
    final bank = TextEditingController(), holder = TextEditingController(), number = TextEditingController(), ifsc = TextEditingController(), branch = TextEditingController(), opening = TextEditingController(text: '0');
    String type = 'current';
    final ok = await showFormDialog(
      context,
      title: 'Add bank account',
      fields: (setS) => [
        TextFormField(controller: bank, decoration: const InputDecoration(labelText: 'Bank name *'), validator: (v) => requiredText(v, min: 2)),
        TextFormField(controller: holder, decoration: const InputDecoration(labelText: 'Account holder *'), validator: (v) => requiredText(v, min: 2)),
        TextFormField(controller: number, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Account number *', helperText: 'Stored encrypted; only the last 4 digits are ever shown'), validator: (v) => RegExp(r'^\d{6,20}$').hasMatch((v ?? '').trim()) ? null : '6–20 digits'),
        Row(children: [
          Expanded(child: TextFormField(controller: ifsc, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'IFSC'), validator: (v) => (v == null || v.trim().isEmpty || RegExp(r'^[A-Za-z]{4}0[A-Za-z0-9]{6}$').hasMatch(v.trim())) ? null : 'Invalid IFSC')),
          const SizedBox(width: 12),
          Expanded(child: TextFormField(controller: branch, decoration: const InputDecoration(labelText: 'Branch'))),
        ]),
        Row(children: [
          Expanded(child: DropdownButtonFormField<String>(initialValue: type, decoration: const InputDecoration(labelText: 'Type'), items: const [DropdownMenuItem(value: 'current', child: Text('Current')), DropdownMenuItem(value: 'savings', child: Text('Savings')), DropdownMenuItem(value: 'cash_credit', child: Text('Cash credit')), DropdownMenuItem(value: 'other', child: Text('Other'))], onChanged: (v) => type = v ?? type)),
          const SizedBox(width: 12),
          Expanded(child: TextFormField(controller: opening, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Opening balance (₹)'), validator: optionalNumber)),
        ]),
      ],
      onSave: () => api.post('/accounts/bank-accounts', {'bank_name': bank.text.trim(), 'account_holder': holder.text.trim(), 'account_number': number.text.trim(), 'ifsc_code': nullIfEmpty(ifsc.text), 'branch': nullIfEmpty(branch.text), 'account_type': type, 'opening_balance': num.tryParse(opening.text.trim()) ?? 0}),
    );
    for (final c in [bank, holder, number, ifsc, branch, opening]) {
      c.dispose();
    }
    if (ok) _load();
  }

  /// Passbook for one bank: every income and expense booked to it, with the balance after each.
  Future<void> _statement(Map<String, dynamic> a) async {
    final Map<String, dynamic> d;
    try {
      d = await context.read<ApiClient>().get('/accounts/bank-accounts/${a['id']}/statement') as Map<String, dynamic>;
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    final items = (d['items'] as List).cast<Map<String, dynamic>>();
    final t = Theme.of(context);
    Widget stat(String label, String value, {Color? color}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: t.textTheme.bodySmall),
            Text(value, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: color)),
          ]),
        );
    await showDialog<void>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text('${a['bank_name']} · statement'),
        content: SizedBox(
          width: 640,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              stat('Opening', money(d['opening_balance'] as num, decimals: true)),
              stat('Money in', money(d['total_in'] as num, decimals: true), color: AppColors.success),
              stat('Money out', money(d['total_out'] as num, decimals: true), color: AppColors.danger),
              stat('Balance', money(d['balance'] as num, decimals: true)),
            ]),
            const Divider(height: 24),
            if (items.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Text('No entries yet. Income and expenses booked to this bank will appear here.'))
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final x = items[i];
                    final credit = x['direction'] == 'credit';
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(credit ? Icons.south_west : Icons.north_east, size: 18, color: credit ? AppColors.success : AppColors.danger),
                      title: Text(x['description'] as String),
                      subtitle: Text('${dateText(x['entry_date'])} · ${methodLabel(x['method'] as String)}${x['transaction_ref'] == null ? '' : ' · ${x['transaction_ref']}'}'),
                      trailing: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text('${credit ? '+' : '−'}${money(x['amount'] as num, decimals: true)}', style: TextStyle(fontWeight: FontWeight.w700, color: credit ? AppColors.success : AppColors.danger)),
                        Text('Balance ${money(x['balance_after'] as num, decimals: true)}', style: t.textTheme.labelSmall),
                      ]),
                    );
                  },
                ),
              ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Close'))],
      ),
    );
  }

  Future<void> _toggle(Map<String, dynamic> a) async {
    try {
      await context.read<ApiClient>().patch('/accounts/bank-accounts/${a['id']}/active', {'is_active': !(a['is_active'] as bool)});
      _load();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final canEdit = context.watch<AuthProvider>().can('finance_bank', 'edit');
    return ListView(padding: const EdgeInsets.all(24), children: [
      if (canEdit) Align(alignment: Alignment.centerLeft, child: FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add bank account'))),
      if (canEdit) const SizedBox(height: 16),
      if (_loading) const LoadingView() else if (_error != null) ErrorView(message: _error!, onRetry: _load) else if (_rows.isEmpty)
        const AppCard(child: EmptyView(message: 'No bank accounts yet', icon: Icons.account_balance_outlined))
      else
        Wrap(spacing: 16, runSpacing: 16, children: [
          for (final a in _rows)
            SizedBox(
              width: 360,
              child: AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Expanded(child: Text(a['bank_name'] as String, style: t.textTheme.titleMedium)), StatusBadge((a['is_active'] as bool) ? 'active' : 'cancelled', label: (a['is_active'] as bool) ? 'Active' : 'Inactive')]),
                  const SizedBox(height: 6),
                  Text(a['account_holder'] as String),
                  Text('${a['account_number_masked'] ?? '—'}${a['ifsc_code'] == null ? '' : ' · ${a['ifsc_code']}'}', style: t.textTheme.bodySmall),
                  const SizedBox(height: 12),
                  Text('Balance', style: t.textTheme.bodySmall),
                  Text(money(a['current_balance'] as num, decimals: true), style: t.textTheme.headlineSmall),
                  Wrap(alignment: WrapAlignment.end, children: [
                    TextButton.icon(onPressed: () => _statement(a), icon: const Icon(Icons.receipt_long_outlined, size: 18), label: const Text('View statement')),
                    if (canEdit) TextButton(onPressed: () => _toggle(a), child: Text((a['is_active'] as bool) ? 'Deactivate' : 'Activate')),
                  ]),
                ]),
              ),
            ),
        ]),
    ]);
  }
}
