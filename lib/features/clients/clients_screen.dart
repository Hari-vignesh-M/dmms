import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/paged_table.dart';
import 'client_form.dart';

class ClientsScreen extends StatefulWidget {
  const ClientsScreen({super.key});

  @override
  State<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends State<ClientsScreen> {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/clients');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (await showClientForm(context, context.read<ApiClient>()) && mounted) {
      showMessage(context, 'Client created');
      _c.load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      PageHeader(
        title: 'Clients',
        subtitle: 'Packages, teams and payment status for every client.',
        actions: [if (auth.can('clients', 'create')) FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add client'))],
      ),
      PagedTable(
        controller: _c,
        emptyMessage: 'No clients match',
        onRowTap: (r) => context.go('/clients/${r['id']}'),
        filters: [
          SizedBox(
            width: 180,
            child: DropdownButtonFormField<String?>(
              initialValue: null,
              decoration: const InputDecoration(labelText: 'Status'),
              items: [const DropdownMenuItem(value: null, child: Text('All')), for (final s in clientStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))],
              onChanged: (v) => _c.setFilter('status', v),
            ),
          ),
          SizedBox(
            width: 180,
            child: DropdownButtonFormField<String?>(
              initialValue: null,
              decoration: const InputDecoration(labelText: 'Payment'),
              items: [const DropdownMenuItem(value: null, child: Text('All')), for (final s in paymentFrequencies) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))],
              onChanged: (v) => _c.setFilter('payment_frequency', v),
            ),
          ),
        ],
        columns: [
          TableColumn('Client', (r) => Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r['business_name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${r['client_code']} · ${r['contact_person'] ?? '—'}', style: Theme.of(context).textTheme.bodySmall),
              ])),
          TableColumn('Coordinator', (r) => Text((r['coordinator'] as Map?)?['full_name'] as String? ?? '—')),
          TableColumn('Package', (r) => Text('${money(r['monthly_package_amount'] as num?)} / ${r['payment_frequency']}')),
          TableColumn('Videos/mo', (r) => Text('${r['videos_per_month']}')),
          TableColumn('Pending', (r) => Text(money(r['pending_amount'] as num?), style: TextStyle(color: (r['pending_amount'] as num) > 0 ? const Color(0xFFB45309) : null, fontWeight: FontWeight.w600))),
          TableColumn('Status', (r) => StatusBadge(r['status'] as String)),
        ],
        mobileTitle: (r) => Text(r['business_name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
        mobileSubtitle: (r) => Text('${r['contact_person'] ?? '—'} · pending ${money(r['pending_amount'] as num?)}'),
        rowActions: (r) => const Icon(Icons.chevron_right),
      ),
    ]);
  }
}
