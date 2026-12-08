import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';

/// Shows only the KPIs the user is permitted to see (the API filters them too).
/// Later phases extend /dashboard/summary with production, attendance and finance KPIs.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<Map<String, dynamic>> _future = _load();

  Future<Map<String, dynamic>> _load() async => (await context.read<ApiClient>().get('/dashboard/summary')) as Map<String, dynamic>;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final first = auth.name.split(' ').first;
    return FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snap) {
        Widget body;
        if (snap.connectionState != ConnectionState.done) {
          body = const LoadingView();
        } else if (snap.hasError) {
          body = ErrorView(message: errorText(snap.error!), onRetry: () => setState(() => _future = _load()));
        } else {
          body = _content(context, snap.data!);
        }
        return ListView(padding: const EdgeInsets.all(24), children: [
          PageHeader(title: 'Hello, $first', subtitle: '${auth.roleName} dashboard'),
          body,
        ]);
      },
    );
  }

  Widget _content(BuildContext context, Map<String, dynamic> d) {
    final cards = <Widget>[
      if (d['activeEmployees'] != null) KpiCard(label: 'Active employees', value: '${d['activeEmployees']}', icon: Icons.groups_outlined, hint: 'of ${d['totalEmployees']} total'),
      if (d['activeClients'] != null) KpiCard(label: 'Active clients', value: '${d['activeClients']}', icon: Icons.business_center_outlined),
      if (d['newClientsThisMonth'] != null) KpiCard(label: 'New clients this month', value: '${d['newClientsThisMonth']}', icon: Icons.person_add_alt_outlined),
      if (d['departments'] != null) KpiCard(label: 'Departments', value: '${d['departments']}', icon: Icons.account_tree_outlined),
      if (d['projectsInProgress'] != null) KpiCard(label: 'Projects in progress', value: '${d['projectsInProgress']}', icon: Icons.folder_copy_outlined),
      if (d['videosPlanned'] != null) KpiCard(label: 'Videos planned', value: '${d['videosPlanned']}', icon: Icons.movie_filter_outlined),
      if (d['videosCompleted'] != null) KpiCard(label: 'Videos completed', value: '${d['videosCompleted']}', icon: Icons.check_circle_outline),
      if (d['videosPending'] != null) KpiCard(label: 'Videos pending', value: '${d['videosPending']}', icon: Icons.pending_actions_outlined),
      if (d['pendingDeliveries'] != null) KpiCard(label: 'Pending deliveries', value: '${d['pendingDeliveries']}', icon: Icons.local_shipping_outlined),
      if (d['delayedVideos'] != null) KpiCard(label: 'Delayed videos', value: '${d['delayedVideos']}', icon: Icons.schedule_outlined),
      if (d['revenueThisMonth'] != null) KpiCard(label: 'Income this month', value: money(d['revenueThisMonth'] as num), icon: Icons.south_west),
      if (d['expensesThisMonth'] != null) KpiCard(label: 'Expenses this month', value: money(d['expensesThisMonth'] as num), icon: Icons.north_east),
      if (d['outstandingPayments'] != null) KpiCard(label: 'Pending payments', value: money(d['outstandingPayments'] as num), icon: Icons.hourglass_bottom, hint: '${d['overdueInvoices'] ?? 0} overdue invoices'),
      if (d['payrollPending'] != null) KpiCard(label: 'Payslips to pay', value: '${d['payrollPending']}', icon: Icons.payments_outlined),
      if (d['equipmentAvailable'] != null) KpiCard(label: 'Equipment available', value: '${d['equipmentAvailable']}', icon: Icons.camera_alt_outlined, hint: '${d['equipmentAssigned']} issued'),
      if (d['equipmentIssues'] != null) KpiCard(label: 'Equipment needing attention', value: '${d['equipmentIssues']}', icon: Icons.build_circle_outlined, hint: '${d['equipmentOverdue'] ?? 0} returns overdue'),
      if (d['attendanceToday'] != null) KpiCard(label: 'Checked in today', value: '${d['attendanceToday']}', icon: Icons.fingerprint),
      if (d['onLeaveToday'] != null) KpiCard(label: 'On leave today', value: '${d['onLeaveToday']}', icon: Icons.event_busy_outlined),
    ];
    final charts = <Widget>[
      if (d['employeesByDepartment'] is List && (d['employeesByDepartment'] as List).isNotEmpty) _BarCard(title: 'Employees by department', data: d['employeesByDepartment'] as List),
      if (d['clientsByStatus'] is List && (d['clientsByStatus'] as List).isNotEmpty) _BarCard(title: 'Clients by status', data: d['clientsByStatus'] as List),
      if (d['videosByStage'] is List && (d['videosByStage'] as List).isNotEmpty) _BarCard(title: 'Videos by stage', data: d['videosByStage'] as List),
    ];
    if (cards.isEmpty && charts.isEmpty) {
      return const EmptyView(message: 'Your dashboard will fill up as modules are made available to you.', icon: Icons.dashboard_outlined);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 1100 ? 4 : c.maxWidth >= 640 ? 2 : 1;
        final w = (c.maxWidth - (cols - 1) * 16) / cols;
        return Wrap(spacing: 16, runSpacing: 16, children: [for (final k in cards) SizedBox(width: w, child: k)]);
      }),
      const SizedBox(height: 20),
      LayoutBuilder(builder: (context, c) {
        final two = c.maxWidth >= 900 && charts.length > 1;
        final w = two ? (c.maxWidth - 16) / 2 : c.maxWidth;
        return Wrap(spacing: 16, runSpacing: 16, children: [for (final ch in charts) SizedBox(width: w, child: ch)]);
      }),
    ]);
  }
}

class _BarCard extends StatelessWidget {
  const _BarCard({required this.title, required this.data});
  final String title;
  final List data;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final maxV = data.map((e) => (e['value'] as num).toDouble()).fold<double>(1, (a, b) => b > a ? b : a);
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: t.textTheme.titleMedium),
        const SizedBox(height: 18),
        SizedBox(
          height: 220,
          child: BarChart(BarChartData(
            maxY: maxV + 1,
            gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: t.colorScheme.outline, strokeWidth: 1)),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 28, interval: maxV > 5 ? null : 1, getTitlesWidget: (v, m) => Text(v.toInt().toString(), style: t.textTheme.labelSmall))),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 36,
                  getTitlesWidget: (v, m) {
                    final i = v.toInt();
                    if (i < 0 || i >= data.length) return const SizedBox();
                    final name = StatusBadge.pretty('${data[i]['name']}'.replaceAll(' ', '_'));
                    return Padding(padding: const EdgeInsets.only(top: 8), child: Text(name.length > 11 ? '${name.substring(0, 10)}…' : name, style: t.textTheme.labelSmall));
                  },
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < data.length; i++)
                BarChartGroupData(x: i, barRods: [
                  BarChartRodData(toY: (data[i]['value'] as num).toDouble(), width: 22, color: i.isEven ? AppColors.primary : AppColors.secondary, borderRadius: const BorderRadius.vertical(top: Radius.circular(6))),
                ]),
            ],
          )),
        ),
      ]),
    );
  }
}
