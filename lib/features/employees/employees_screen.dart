import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/paged_table.dart';
import 'employee_form.dart';

class EmployeesScreen extends StatefulWidget {
  const EmployeesScreen({super.key});

  @override
  State<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends State<EmployeesScreen> {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/employees');
  List<Map<String, dynamic>> _depts = [];

  @override
  void initState() {
    super.initState();
    Lookups(context.read<ApiClient>()).departments().then((d) {
      if (mounted) setState(() => _depts = d);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (await showEmployeeForm(context, context.read<ApiClient>()) && mounted) {
      showMessage(context, 'Employee created. An invitation email has been sent.');
      _c.load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      PageHeader(
        title: 'Employees',
        subtitle: 'Everyone on the team, their department and role.',
        actions: [if (auth.can('employees', 'create')) FilledButton.icon(onPressed: _add, icon: const Icon(Icons.person_add_alt_1_outlined), label: const Text('Add employee'))],
      ),
      PagedTable(
        controller: _c,
        emptyMessage: 'No employees match',
        onRowTap: (r) => context.go('/employees/${r['id']}'),
        filters: [
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<String?>(
              initialValue: null,
              decoration: const InputDecoration(labelText: 'Department'),
              items: [const DropdownMenuItem(value: null, child: Text('All')), for (final d in _depts) DropdownMenuItem(value: d['id'] as String, child: Text(d['name'] as String))],
              onChanged: (v) => _c.setFilter('department_id', v),
            ),
          ),
          SizedBox(
            width: 180,
            child: DropdownButtonFormField<String?>(
              initialValue: null,
              decoration: const InputDecoration(labelText: 'Status'),
              items: [const DropdownMenuItem(value: null, child: Text('All')), for (final s in employmentStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))],
              onChanged: (v) => _c.setFilter('employment_status', v),
            ),
          ),
        ],
        columns: [
          TableColumn('Employee', (r) => Row(mainAxisSize: MainAxisSize.min, children: [
                CircleAvatar(radius: 16, backgroundColor: Theme.of(context).colorScheme.primaryContainer, child: Text(initials(r['full_name'] as String), style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700))),
                const SizedBox(width: 10),
                Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r['full_name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(r['email'] as String, style: Theme.of(context).textTheme.bodySmall),
                ]),
              ])),
          TableColumn('ID', (r) => Text(r['employee_code'] as String)),
          TableColumn('Department', (r) => Text((r['department'] as Map?)?['name'] as String? ?? '—')),
          TableColumn('Designation', (r) => Text((r['designation'] as Map?)?['name'] as String? ?? '—')),
          TableColumn('Role', (r) => Text((r['role'] as Map?)?['name'] as String? ?? '—')),
          TableColumn('Status', (r) => StatusBadge(r['employment_status'] as String)),
        ],
        mobileTitle: (r) => Text(r['full_name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
        mobileSubtitle: (r) => Text('${(r['designation'] as Map?)?['name'] ?? (r['role'] as Map?)?['name'] ?? ''} · ${r['employee_code']}'),
        rowActions: (r) => const Icon(Icons.chevron_right),
      ),
    ]);
  }
}
