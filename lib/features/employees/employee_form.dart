import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';
import 'reset_password_dialog.dart';

const employmentStatuses = ['active', 'probation', 'on_leave', 'resigned', 'terminated', 'inactive'];

/// Create (row == null) or edit an employee. Returns true when saved.
Future<bool> showEmployeeForm(BuildContext context, ApiClient api, {Map<String, dynamic>? row}) async {
  final lookups = Lookups(api);
  late final List<List<Map<String, dynamic>>> refs;
  try {
    refs = await Future.wait([lookups.roles(), lookups.departments(), lookups.designations(), lookups.employees()]);
  } catch (e) {
    if (context.mounted) showMessage(context, errorText(e), error: true);
    return false;
  }
  if (!context.mounted) return false;
  final roles = refs[0], depts = refs[1], desigs = refs[2];
  final managers = refs[3].where((e) => e['id'] != row?['id']).toList();

  final editing = row != null;
  final name = TextEditingController(text: row?['full_name'] as String? ?? '');
  final email = TextEditingController(text: row?['email'] as String? ?? '');
  final phone = TextEditingController(text: row?['phone'] as String? ?? '');
  final address = TextEditingController(text: row?['address'] as String? ?? '');
  final ecName = TextEditingController(text: row?['emergency_contact_name'] as String? ?? '');
  final ecPhone = TextEditingController(text: row?['emergency_contact_phone'] as String? ?? '');
  final tempPassword = TextEditingController();
  String? roleId = row?['role_id'] as String?;
  String? deptId = row?['department_id'] as String?;
  String? desigId = row?['designation_id'] as String?;
  String? managerId = row?['reporting_manager_id'] as String?;
  String status = row?['employment_status'] as String? ?? 'active';
  DateTime? joined = DateTime.tryParse(row?['date_of_joining'] as String? ?? '');
  final formKey = GlobalKey<FormState>();

  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dc) {
      String? error;
      bool busy = false;
      return StatefulBuilder(builder: (dc, setS) {
        final deptDesigs = desigs.where((d) => deptId == null || d['department_id'] == deptId).toList();
        if (desigId != null && !deptDesigs.any((d) => d['id'] == desigId)) desigId = null;
        final gap = const SizedBox(height: 14);
        Widget two(Widget a, Widget b) => LayoutBuilder(builder: (c, cs) => cs.maxWidth < 520 ? Column(children: [a, gap, b]) : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 14), Expanded(child: b)]));

        return AlertDialog(
          title: Text(editing ? 'Edit employee' : 'Add employee'),
          content: SizedBox(
            width: 680,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (!editing)
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Theme.of(dc).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(10)),
                      child: Row(children: [
                        Icon(tempPassword.text.isEmpty ? Icons.mail_outline : Icons.key_outlined, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(tempPassword.text.isEmpty
                              ? 'An invitation email is sent so the employee can set their own password. To skip the email, set a temporary password below.'
                              : 'No email is sent. Give the employee this temporary password; they must choose their own when they first sign in.'),
                        ),
                      ]),
                    ),
                  if (!editing) ...[
                    TextFormField(
                      controller: tempPassword,
                      onChanged: (_) => setS(() {}),
                      decoration: InputDecoration(
                        labelText: 'Temporary password (optional)',
                        helperText: 'At least $minTempPasswordLength characters. Leave empty to send an invitation email instead.',
                        suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(tooltip: 'Generate', icon: const Icon(Icons.autorenew), onPressed: () => setS(() => tempPassword.text = generateTempPassword())),
                          IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy_outlined), onPressed: tempPassword.text.isEmpty ? null : () => Clipboard.setData(ClipboardData(text: tempPassword.text))),
                        ]),
                      ),
                      validator: (v) => tempPasswordError(v, optional: true),
                    ),
                    gap,
                  ],
                  two(
                    TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Full name *'), validator: (v) => (v == null || v.trim().length < 2) ? 'Required' : null),
                    TextFormField(controller: email, enabled: !editing, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email *'), validator: (v) => (v == null || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim())) ? 'Valid email required' : null),
                  ),
                  gap,
                  two(
                    TextFormField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone')),
                    InkWell(
                      onTap: () async {
                        final d = await showDatePicker(context: dc, initialDate: joined ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime.now().add(const Duration(days: 365)));
                        if (d != null) setS(() => joined = d);
                      },
                      child: InputDecorator(decoration: const InputDecoration(labelText: 'Date of joining', suffixIcon: Icon(Icons.calendar_today_outlined, size: 18)), child: Text(joined == null ? '—' : dateText(joined!.toIso8601String()))),
                    ),
                  ),
                  gap,
                  TextFormField(controller: address, maxLines: 2, decoration: const InputDecoration(labelText: 'Address')),
                  gap,
                  two(
                    DropdownButtonFormField<String>(
                      initialValue: roleId,
                      decoration: const InputDecoration(labelText: 'Role *'),
                      items: [for (final r in roles) DropdownMenuItem(value: r['id'] as String, child: Text(r['name'] as String))],
                      onChanged: (v) => roleId = v,
                      validator: (v) => v == null ? 'Required' : null,
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: status,
                      decoration: const InputDecoration(labelText: 'Employment status'),
                      items: [for (final s in employmentStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))],
                      onChanged: (v) => status = v ?? status,
                    ),
                  ),
                  gap,
                  two(
                    DropdownButtonFormField<String?>(
                      initialValue: deptId,
                      decoration: const InputDecoration(labelText: 'Department'),
                      items: [const DropdownMenuItem(value: null, child: Text('— None —')), for (final d in depts) DropdownMenuItem(value: d['id'] as String, child: Text(d['name'] as String))],
                      onChanged: (v) => setS(() => deptId = v),
                    ),
                    DropdownButtonFormField<String?>(
                      key: ValueKey('desig-$deptId'),
                      initialValue: desigId,
                      decoration: const InputDecoration(labelText: 'Designation'),
                      items: [const DropdownMenuItem(value: null, child: Text('— None —')), for (final d in deptDesigs) DropdownMenuItem(value: d['id'] as String, child: Text(d['name'] as String))],
                      onChanged: (v) => desigId = v,
                    ),
                  ),
                  gap,
                  DropdownButtonFormField<String?>(
                    initialValue: managerId,
                    decoration: const InputDecoration(labelText: 'Reporting manager'),
                    items: [const DropdownMenuItem(value: null, child: Text('— None —')), for (final m in managers) DropdownMenuItem(value: m['id'] as String, child: Text('${m['full_name']} (${m['employee_code']})'))],
                    onChanged: (v) => managerId = v,
                  ),
                  gap,
                  two(
                    TextFormField(controller: ecName, decoration: const InputDecoration(labelText: 'Emergency contact name')),
                    TextFormField(controller: ecPhone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Emergency contact phone')),
                  ),
                  if (error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Align(alignment: Alignment.centerLeft, child: Text(error!, style: TextStyle(color: Theme.of(dc).colorScheme.error)))),
                ]),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(dc, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      final body = <String, dynamic>{
                        'full_name': name.text.trim(),
                        'phone': nullIfEmpty(phone.text),
                        'address': nullIfEmpty(address.text),
                        'date_of_joining': joined == null ? null : ymd(joined!),
                        'department_id': deptId,
                        'designation_id': desigId,
                        'role_id': roleId,
                        'reporting_manager_id': managerId,
                        'emergency_contact_name': nullIfEmpty(ecName.text),
                        'emergency_contact_phone': nullIfEmpty(ecPhone.text),
                        'employment_status': status,
                        if (!editing) 'email': email.text.trim(),
                        if (!editing && tempPassword.text.isNotEmpty) 'password': tempPassword.text,
                      };
                      setS(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        editing ? await api.put('/employees/${row['id']}', body) : await api.post('/employees', body);
                        if (dc.mounted) Navigator.pop(dc, true);
                      } catch (e) {
                        setS(() {
                          busy = false;
                          error = errorText(e);
                        });
                      }
                    },
              child: Text(busy ? 'Saving…' : (editing ? 'Save changes' : (tempPassword.text.isEmpty ? 'Create & invite' : 'Create employee'))),
            ),
          ],
        );
      });
    },
  );
  for (final c in [name, email, phone, address, ecName, ecPhone, tempPassword]) {
    c.dispose();
  }
  return saved ?? false;
}
