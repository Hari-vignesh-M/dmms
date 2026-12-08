import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/date_field.dart';
import '../../core/widgets/month_bar.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  List<Map<String, dynamic>>? _defs;
  String? _error, _key;
  DateTime _from = DateTime.now().subtract(const Duration(days: 30)), _to = DateTime.now();
  String _month = MonthBar.current();
  Map<String, dynamic>? _result;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _loadDefs();
  }

  Future<void> _loadDefs() async {
    try {
      final r = ((await context.read<ApiClient>().get('/reports')) as List).cast<Map<String, dynamic>>();
      if (mounted) setState(() { _defs = r; _key = r.isEmpty ? null : r.first['key'] as String; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Map<String, dynamic>? get _def => _defs?.where((d) => d['key'] == _key).firstOrNull;

  Map<String, dynamic> get _query => {'from': ymd(_from), 'to': ymd(_to), 'month': _month};

  Future<void> _run() async {
    if (_key == null) return;
    setState(() { _running = true; _result = null; });
    try {
      final r = await context.read<ApiClient>().get('/reports/$_key', query: _query) as Map<String, dynamic>;
      if (mounted) setState(() => _result = r);
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _running = false);
  }

  Future<void> _copyCsv() async {
    try {
      final r = await context.read<ApiClient>().get('/reports/$_key', query: {..._query, 'format': 'csv'}) as Map<String, dynamic>;
      await Clipboard.setData(ClipboardData(text: r['csv'] as String));
      if (mounted) showMessage(context, 'CSV copied (${r['rows']} rows). Paste it into Excel or Google Sheets.');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  String _cell(dynamic v) => v == null ? '—' : (v is num ? (v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(2)) : '$v');

  @override
  Widget build(BuildContext context) {
    if (_error != null) return ErrorView(message: _error!, onRetry: _loadDefs);
    final defs = _defs;
    if (defs == null) return const LoadingView();
    final canExport = context.watch<AuthProvider>().can('reports', 'export');
    final def = _def;
    final cols = ((_result?['columns'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final rows = ((_result?['rows'] as List?) ?? const []).cast<Map<String, dynamic>>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      const PageHeader(title: 'Reports', subtitle: 'Choose a report, set the period, and run it. Only data you are allowed to see is included.'),
      if (defs.isEmpty)
        const AppCard(child: EmptyView(message: 'No reports are available for your access level', icon: Icons.assessment_outlined))
      else ...[
        AppCard(
          child: Wrap(spacing: 16, runSpacing: 16, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 280,
              child: DropdownButtonFormField<String>(initialValue: _key, decoration: const InputDecoration(labelText: 'Report'), items: [for (final d in defs) DropdownMenuItem(value: d['key'] as String, child: Text(d['title'] as String))], onChanged: (v) => setState(() { _key = v; _result = null; })),
            ),
            if (def?['ranged'] == true) ...[
              SizedBox(width: 170, child: DateField(label: 'From', value: _from, lastDate: _to, onChanged: (d) => setState(() => _from = d))),
              SizedBox(width: 170, child: DateField(label: 'To', value: _to, firstDate: _from, lastDate: DateTime.now(), onChanged: (d) => setState(() => _to = d))),
            ],
            if (def?['monthly'] == true) MonthBar(month: _month, onChanged: (m) => setState(() => _month = m)),
            FilledButton.icon(onPressed: _running ? null : _run, icon: const Icon(Icons.play_arrow), label: Text(_running ? 'Running…' : 'Run report')),
            if (canExport && _result != null) OutlinedButton.icon(onPressed: _copyCsv, icon: const Icon(Icons.copy_all_outlined), label: const Text('Copy as CSV')),
          ]),
        ),
        const SizedBox(height: 16),
        if (_running) const LoadingView(),
        if (_result != null)
          AppCard(
            padding: EdgeInsets.zero,
            child: rows.isEmpty
                ? const EmptyView(message: 'No data for this report and period')
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 4), child: Text('${_result!['title']} · ${rows.length} row(s)${_result!['truncated'] == true ? ' (limited)' : ''}', style: Theme.of(context).textTheme.titleSmall)),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: MediaQuery.sizeOf(context).width - 340),
                        child: DataTable(
                          columns: [for (final c in cols) DataColumn(label: Text(c['label'] as String))],
                          rows: [for (final r in rows) DataRow(cells: [for (final c in cols) DataCell(Text(_cell(r[c['key']])))])],
                        ),
                      ),
                    ),
                  ]),
          ),
      ],
    ]);
  }
}
