import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';

/// Every employee's own paid payslips. Nobody else's data is reachable from here.
class PayslipsScreen extends StatefulWidget {
  const PayslipsScreen({super.key});

  @override
  State<PayslipsScreen> createState() => _PayslipsScreenState();
}

class _PayslipsScreenState extends State<PayslipsScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = ((await context.read<ApiClient>().get('/payroll/mine')) as List).cast<Map<String, dynamic>>();
      if (mounted) setState(() { _rows = r; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    final rows = _rows;
    if (rows == null) return const LoadingView();
    return ListView(padding: const EdgeInsets.all(24), children: [
      const PageHeader(title: 'My payslips', subtitle: 'Salary you have been paid, with overtime and deductions.'),
      if (rows.isEmpty) const AppCard(child: EmptyView(message: 'No paid payslips yet', icon: Icons.receipt_long_outlined)),
      Wrap(spacing: 16, runSpacing: 16, children: [
        for (final p in rows)
          SizedBox(
            width: 340,
            child: AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Expanded(child: Text(DateFormat('MMMM yyyy').format(DateTime.parse(p['month'] as String)), style: t.textTheme.titleMedium)), const StatusBadge('paid')]),
                const SizedBox(height: 12),
                _line(t, 'Basic salary', money(p['basic_salary'] as num, decimals: true)),
                _line(t, 'Overtime', '+ ${money(p['overtime_amount'] as num, decimals: true)}'),
                _line(t, 'Deductions', '− ${money(p['deductions_total'] as num, decimals: true)}', color: (p['deductions_total'] as num) > 0 ? AppColors.danger : null),
                const Divider(height: 24),
                _line(t, 'Net paid', money(p['net_payable'] as num, decimals: true), bold: true),
                const SizedBox(height: 6),
                Text('Paid on ${dateText(p['paid_on'])}${p['transfer_ref'] == null ? '' : ' · ref ${p['transfer_ref']}'}', style: t.textTheme.bodySmall),
              ]),
            ),
          ),
      ]),
    ]);
  }

  Widget _line(ThemeData t, String l, String v, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [Expanded(child: Text(l, style: t.textTheme.bodyMedium)), Text(v, style: (bold ? t.textTheme.titleMedium : t.textTheme.bodyMedium)?.copyWith(color: color, fontWeight: bold ? FontWeight.w800 : null))]),
      );
}
