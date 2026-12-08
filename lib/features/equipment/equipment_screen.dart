import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/date_field.dart';
import '../../core/widgets/form_dialog.dart';
import '../../core/widgets/paged_table.dart';

const equipmentCategories = ['camera', 'lens', 'tripod', 'microphone', 'light', 'battery', 'memory_card', 'gimbal', 'accessory'];
const equipmentStatuses = ['available', 'assigned', 'in_use', 'under_maintenance', 'damaged', 'lost'];
const _manualStatuses = ['available', 'under_maintenance', 'damaged', 'lost'];
const _conditions = ['new', 'good', 'fair', 'poor'];

class EquipmentScreen extends StatefulWidget {
  const EquipmentScreen({super.key});

  @override
  State<EquipmentScreen> createState() => _EquipmentScreenState();
}

class _EquipmentScreenState extends State<EquipmentScreen> {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/equipment');
  Map<String, dynamic>? _summary;
  List<Map<String, dynamic>> _mine = [];
  String? _category, _status;

  @override
  void initState() {
    super.initState();
    _loadExtras();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _loadExtras() async {
    final api = context.read<ApiClient>();
    try {
      final r = await Future.wait([api.get('/equipment/summary'), api.get('/equipment/mine')]);
      if (mounted) setState(() { _summary = r[0] as Map<String, dynamic>; _mine = (r[1] as List).cast<Map<String, dynamic>>(); });
    } catch (_) {/* summary is informational */}
  }

  void _refresh() {
    _c.load();
    _loadExtras();
  }

  Future<void> _edit([Map<String, dynamic>? row]) async {
    final api = context.read<ApiClient>();
    final name = TextEditingController(text: row?['name'] as String? ?? '');
    final brand = TextEditingController(text: row?['brand'] as String? ?? '');
    final model = TextEditingController(text: row?['model'] as String? ?? '');
    final serial = TextEditingController(text: row?['serial_number'] as String? ?? '');
    final price = TextEditingController(text: row?['purchase_price'] == null ? '' : '${row!['purchase_price']}');
    final remarks = TextEditingController(text: row?['remarks'] as String? ?? '');
    String category = row?['category'] as String? ?? 'camera';
    String condition = row?['condition'] as String? ?? 'good';
    String? status = row == null ? null : (_manualStatuses.contains(row['status']) ? row['status'] as String : null);
    DateTime? bought = DateTime.tryParse(row?['purchase_date'] as String? ?? '');
    final issued = row != null && !_manualStatuses.contains(row['status']);

    final ok = await showFormDialog(
      context,
      title: row == null ? 'Add equipment' : 'Edit equipment',
      width: 520,
      fields: (setS) => [
        TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Name *'), validator: (v) => requiredText(v, min: 2)),
        DropdownButtonFormField<String>(initialValue: category, decoration: const InputDecoration(labelText: 'Category *'), items: [for (final c in equipmentCategories) DropdownMenuItem(value: c, child: Text(StatusBadge.pretty(c)))], onChanged: (v) => category = v ?? category),
        Row(children: [Expanded(child: TextFormField(controller: brand, decoration: const InputDecoration(labelText: 'Brand'))), const SizedBox(width: 12), Expanded(child: TextFormField(controller: model, decoration: const InputDecoration(labelText: 'Model')))]),
        TextFormField(controller: serial, decoration: const InputDecoration(labelText: 'Serial number')),
        Row(children: [
          Expanded(child: DateField(label: 'Purchase date', value: bought, onChanged: (d) => setS(() => bought = d))),
          const SizedBox(width: 12),
          Expanded(child: TextFormField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Purchase price (₹)'), validator: optionalNumber)),
        ]),
        DropdownButtonFormField<String>(initialValue: condition, decoration: const InputDecoration(labelText: 'Condition'), items: [for (final c in _conditions) DropdownMenuItem(value: c, child: Text(StatusBadge.pretty(c)))], onChanged: (v) => condition = v ?? condition),
        if (row != null)
          issued
              ? const Text('This item is currently issued. Record its return to change the status.')
              : DropdownButtonFormField<String>(initialValue: status, decoration: const InputDecoration(labelText: 'Status'), items: [for (final s in _manualStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))], onChanged: (v) => status = v),
        TextFormField(controller: remarks, maxLines: 2, decoration: const InputDecoration(labelText: 'Remarks')),
      ],
      onSave: () async {
        final body = {
          'name': name.text.trim(), 'category': category, 'brand': nullIfEmpty(brand.text), 'model': nullIfEmpty(model.text), 'serial_number': nullIfEmpty(serial.text),
          'purchase_date': bought == null ? null : ymd(bought!), 'purchase_price': nullIfEmpty(price.text) == null ? null : num.parse(price.text.trim()),
          'condition': condition, 'remarks': nullIfEmpty(remarks.text),
          if (row != null && !issued && status != null) 'status': status,
        };
        if (row == null) {
          await api.post('/equipment', body);
        } else {
          await api.put('/equipment/${row['id']}', body);
        }
      },
    );
    for (final c in [name, brand, model, serial, price, remarks]) {
      c.dispose();
    }
    if (ok) _refresh();
  }

  Future<void> _issue(Map<String, dynamic> row) async {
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
    DateTime? due = DateTime.now().add(const Duration(days: 7));
    final ok = await showFormDialog(
      context,
      title: 'Issue ${row['name']}',
      saveLabel: 'Issue',
      fields: (setS) => [
        DropdownButtonFormField<String>(initialValue: emp, isExpanded: true, decoration: const InputDecoration(labelText: 'Issue to *'), items: [for (final e in emps) DropdownMenuItem(value: e['id'] as String, child: Text(e['full_name'] as String))], onChanged: (v) => emp = v, validator: (v) => v == null ? 'Choose an employee' : null),
        DateField(label: 'Expected return', value: due, firstDate: DateTime.now(), onChanged: (d) => setS(() => due = d)),
      ],
      onSave: () => api.post('/equipment/${row['id']}/issue', {'employee_id': emp, 'expected_return_date': due == null ? null : ymd(due!)}),
    );
    if (ok) {
      _refresh();
      if (mounted) showMessage(context, '${row['name']} issued');
    }
  }

  Future<void> _return(Map<String, dynamic> row) async {
    final api = context.read<ApiClient>();
    String outcome = 'available';
    final damage = TextEditingController();
    final ok = await showFormDialog(
      context,
      title: 'Return ${row['name']}',
      saveLabel: 'Record return',
      fields: (setS) => [
        DropdownButtonFormField<String>(
          initialValue: outcome,
          decoration: const InputDecoration(labelText: 'Condition on return'),
          items: const [
            DropdownMenuItem(value: 'available', child: Text('Good — back on the shelf')),
            DropdownMenuItem(value: 'under_maintenance', child: Text('Needs maintenance')),
            DropdownMenuItem(value: 'damaged', child: Text('Damaged')),
            DropdownMenuItem(value: 'lost', child: Text('Lost')),
          ],
          onChanged: (v) => setS(() => outcome = v ?? outcome),
        ),
        if (outcome != 'available') TextFormField(controller: damage, maxLines: 2, decoration: InputDecoration(labelText: outcome == 'damaged' ? 'Damage details *' : 'Details'), validator: (v) => outcome == 'damaged' ? requiredText(v, min: 3) : null),
      ],
      onSave: () => api.post('/equipment/${row['id']}/return', {'outcome': outcome, 'damage_details': outcome == 'available' ? null : nullIfEmpty(damage.text)}),
    );
    damage.dispose();
    if (ok) _refresh();
  }

  Future<void> _maintenance(Map<String, dynamic> row) async {
    final api = context.read<ApiClient>();
    final desc = TextEditingController();
    final cost = TextEditingController(text: '0');
    bool hold = row['status'] == 'available';
    final canHold = row['status'] == 'available';
    final ok = await showFormDialog(
      context,
      title: 'Log maintenance · ${row['name']}',
      fields: (setS) => [
        TextFormField(controller: desc, maxLines: 2, decoration: const InputDecoration(labelText: 'What was done / needed *'), validator: (v) => requiredText(v, min: 3)),
        TextFormField(controller: cost, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Cost (₹)'), validator: optionalNumber),
        if (canHold) CheckboxListTile(contentPadding: EdgeInsets.zero, value: hold, onChanged: (v) => setS(() => hold = v ?? false), title: const Text('Mark as under maintenance')),
      ],
      onSave: () => api.post('/equipment/${row['id']}/maintenance', {'description': desc.text.trim(), 'cost': num.tryParse(cost.text.trim()) ?? 0, 'mark_under_maintenance': canHold && hold}),
    );
    desc.dispose();
    cost.dispose();
    if (ok) _refresh();
  }

  Future<void> _history(Map<String, dynamic> row) async {
    Map<String, dynamic> d;
    try {
      d = await context.read<ApiClient>().get('/equipment/${row['id']}') as Map<String, dynamic>;
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
      return;
    }
    if (!mounted) return;
    final a = (d['assignments'] as List).cast<Map<String, dynamic>>();
    final m = (d['maintenance'] as List).cast<Map<String, dynamic>>();
    await showDialog<void>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text('${d['name']} · ${d['equipment_code']}'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Issue history', style: Theme.of(dc).textTheme.titleSmall),
              if (a.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('Never issued')),
              for (final x in a)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(((x['employee'] as Map?)?['full_name'] as String?) ?? (x['team'] as String? ?? '—')),
                  subtitle: Text('${dateText(x['issue_date'])} → ${x['actual_return_date'] == null ? 'not returned${x['expected_return_date'] == null ? '' : ' (due ${dateText(x['expected_return_date'])})'}' : dateText(x['actual_return_date'])}${x['damage_details'] == null ? '' : '\n${x['damage_details']}'}'),
                ),
              const SizedBox(height: 12),
              Text('Maintenance', style: Theme.of(dc).textTheme.titleSmall),
              if (m.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No maintenance logged')),
              for (final x in m) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(x['description'] as String? ?? ''), subtitle: Text(dateText(x['maintenance_date'])), trailing: Text(money(x['cost'] as num?))),
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Close'))],
      ),
    );
  }

  Future<void> _delete(Map<String, dynamic> row) async {
    if (!await confirmDialog(context, title: 'Delete equipment?', message: '${row['name']} (${row['equipment_code']}) and its history will be removed.', confirmLabel: 'Delete', destructive: true) || !mounted) return;
    try {
      await context.read<ApiClient>().delete('/equipment/${row['id']}');
      _refresh();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final s = _summary;
    return ListView(padding: const EdgeInsets.all(24), children: [
      PageHeader(title: 'Equipment', subtitle: 'Cameras, lenses and gear: who has what, and what needs attention.', actions: [
        if (auth.can('equipment', 'create')) FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('Add equipment')),
      ]),
      if (s != null)
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 1000 ? 5 : c.maxWidth >= 600 ? 3 : 1;
          final w = (c.maxWidth - (cols - 1) * 16) / cols;
          Widget k(String l, num v, IconData i, {String? hint}) => SizedBox(width: w, child: KpiCard(label: l, value: '$v', icon: i, hint: hint));
          return Wrap(spacing: 16, runSpacing: 16, children: [
            k('Total items', s['total'] as num, Icons.inventory_2_outlined, hint: 'Worth ${money(s['total_value'] as num)}'),
            k('Available', s['available'] as num, Icons.check_circle_outline),
            k('Issued', s['assigned'] as num, Icons.assignment_ind_outlined),
            k('Needs attention', (s['damaged'] as num) + (s['under_maintenance'] as num) + (s['lost'] as num), Icons.build_circle_outlined, hint: 'Maintenance spend ${money(s['maintenance_cost'] as num)}'),
            k('Overdue returns', s['overdue_returns'] as num, Icons.assignment_late_outlined),
          ]);
        }),
      if (_mine.isNotEmpty) ...[
        const SizedBox(height: 20),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Issued to you', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final x in _mine)
              ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.videocam_outlined), title: Text('${(x['equipment'] as Map)['name']} · ${(x['equipment'] as Map)['equipment_code']}'), subtitle: Text('Since ${dateText(x['issue_date'])}${x['expected_return_date'] == null ? '' : ' · return by ${dateText(x['expected_return_date'])}'}')),
          ]),
        ),
      ],
      const SizedBox(height: 20),
      PagedTable(
        controller: _c,
        emptyMessage: 'No equipment yet',
        filters: [
          DropdownButton<String?>(value: _category, hint: const Text('All categories'), items: [const DropdownMenuItem(value: null, child: Text('All categories')), for (final c in equipmentCategories) DropdownMenuItem(value: c, child: Text(StatusBadge.pretty(c)))], onChanged: (v) { setState(() => _category = v); _c.setFilter('category', v); }),
          DropdownButton<String?>(value: _status, hint: const Text('All statuses'), items: [const DropdownMenuItem(value: null, child: Text('All statuses')), for (final c in equipmentStatuses) DropdownMenuItem(value: c, child: Text(StatusBadge.pretty(c)))], onChanged: (v) { setState(() => _status = v); _c.setFilter('status', v); }),
        ],
        columns: [
          TableColumn('Code', (r) => Text(r['equipment_code'] as String, style: const TextStyle(fontWeight: FontWeight.w700))),
          TableColumn('Item', (r) => Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [Text(r['name'] as String), if (r['brand'] != null || r['model'] != null) Text('${r['brand'] ?? ''} ${r['model'] ?? ''}'.trim(), style: Theme.of(context).textTheme.bodySmall)])),
          TableColumn('Category', (r) => Text(StatusBadge.pretty(r['category'] as String))),
          TableColumn('Status', (r) => StatusBadge(r['status'] as String)),
          TableColumn('Issued to', (r) {
            final cur = r['current'] as Map<String, dynamic>?;
            if (cur == null) return const Text('—');
            final who = ((cur['employee'] as Map?)?['full_name'] as String?) ?? (cur['team'] as String? ?? '—');
            return Text(cur['expected_return_date'] == null ? who : '$who · due ${dateText(cur['expected_return_date'])}', style: TextStyle(color: r['overdue'] == true ? AppColors.danger : null, fontWeight: r['overdue'] == true ? FontWeight.w700 : null));
          }),
          TableColumn('Condition', (r) => Text(StatusBadge.pretty(r['condition'] as String))),
        ],
        mobileTitle: (r) => Text('${r['name']} · ${r['equipment_code']}'),
        mobileSubtitle: (r) => Text(StatusBadge.pretty(r['status'] as String)),
        rowActions: (r) {
          final status = r['status'] as String;
          final isIssued = status == 'assigned' || status == 'in_use';
          return PopupMenuButton<String>(
            tooltip: 'Actions',
            onSelected: (v) {
              switch (v) {
                case 'issue': _issue(r);
                case 'return': _return(r);
                case 'edit': _edit(r);
                case 'maintenance': _maintenance(r);
                case 'history': _history(r);
                case 'delete': _delete(r);
              }
            },
            itemBuilder: (_) => [
              if (status == 'available' && auth.can('equipment', 'assign')) const PopupMenuItem(value: 'issue', child: Text('Issue to employee')),
              if (isIssued && auth.can('equipment', 'assign')) const PopupMenuItem(value: 'return', child: Text('Record return')),
              if (auth.can('equipment', 'edit')) const PopupMenuItem(value: 'edit', child: Text('Edit')),
              if (auth.can('equipment', 'edit')) const PopupMenuItem(value: 'maintenance', child: Text('Log maintenance')),
              const PopupMenuItem(value: 'history', child: Text('History')),
              if (auth.can('equipment', 'delete')) const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          );
        },
      ),
    ]);
  }
}
