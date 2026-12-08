import 'package:flutter/material.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';

const clientStatuses = ['lead', 'active', 'paused', 'completed', 'cancelled'];
const paymentFrequencies = ['monthly', 'weekly', 'custom'];

/// Create (row == null) or edit a client. Returns true when saved.
Future<bool> showClientForm(BuildContext context, ApiClient api, {Map<String, dynamic>? row}) async {
  List<Map<String, dynamic>> employees = [];
  try {
    employees = await Lookups(api).employees();
  } catch (e) {
    if (context.mounted) showMessage(context, errorText(e), error: true);
    return false;
  }
  if (!context.mounted) return false;

  final editing = row != null;
  String t(String k) => row?[k]?.toString() ?? '';
  final ctrl = {
    for (final k in ['business_name', 'contact_person', 'phone', 'whatsapp', 'email', 'instagram', 'facebook', 'business_category', 'notes']) k: TextEditingController(text: t(k)),
    'monthly_package_amount': TextEditingController(text: row == null ? '' : t('monthly_package_amount')),
    'collected_amount': TextEditingController(text: row == null ? '0' : t('collected_amount')),
    'videos_per_month': TextEditingController(text: row == null ? '0' : t('videos_per_month')),
    'videos_per_week': TextEditingController(text: row == null ? '0' : t('videos_per_week')),
    'payment_due_day': TextEditingController(text: t('payment_due_day')),
  };
  DateTime? start = DateTime.tryParse(t('project_start_date'));
  DateTime? end = DateTime.tryParse(t('project_end_date'));
  String status = row?['status'] as String? ?? 'active';
  String freq = row?['payment_frequency'] as String? ?? 'monthly';
  String? coordinatorId = row?['coordinator_id'] as String?;
  final formKey = GlobalKey<FormState>();

  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dc) {
      String? error;
      bool busy = false;
      return StatefulBuilder(builder: (dc, setS) {
        const gap = SizedBox(height: 14);
        Widget two(Widget a, Widget b) => LayoutBuilder(builder: (c, cs) => cs.maxWidth < 520 ? Column(children: [a, gap, b]) : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 14), Expanded(child: b)]));
        Widget field(String k, String label, {TextInputType? type, String? Function(String?)? v}) => TextFormField(controller: ctrl[k], keyboardType: type, decoration: InputDecoration(labelText: label), validator: v);
        String? num0(String? v) => (v == null || v.trim().isEmpty || double.tryParse(v.trim()) != null) ? null : 'Enter a number';
        String? int0(String? v) => (v == null || v.trim().isEmpty || int.tryParse(v.trim()) != null) ? null : 'Whole number';
        Widget date(String label, DateTime? value, void Function(DateTime) set) => InkWell(
              onTap: () async {
                final d = await showDatePicker(context: dc, initialDate: value ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
                if (d != null) setS(() => set(d));
              },
              child: InputDecorator(decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)), child: Text(value == null ? '—' : dateText(value.toIso8601String()))),
            );

        return AlertDialog(
          title: Text(editing ? 'Edit client' : 'Add client'),
          content: SizedBox(
            width: 720,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  two(field('business_name', 'Client / business name *', v: (v) => (v == null || v.trim().length < 2) ? 'Required' : null), field('contact_person', 'Contact person')),
                  gap,
                  two(field('phone', 'Phone', type: TextInputType.phone), field('whatsapp', 'WhatsApp number', type: TextInputType.phone)),
                  gap,
                  two(field('email', 'Email', type: TextInputType.emailAddress, v: (v) => (v == null || v.trim().isEmpty || RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim())) ? null : 'Invalid email'), field('business_category', 'Business category')),
                  gap,
                  two(field('instagram', 'Instagram ID / link'), field('facebook', 'Facebook page')),
                  gap,
                  two(date('Project start', start, (d) => start = d), date('Project end', end, (d) => end = d)),
                  gap,
                  two(
                    DropdownButtonFormField<String?>(
                      initialValue: coordinatorId,
                      decoration: const InputDecoration(labelText: 'Assigned coordinator'),
                      items: [const DropdownMenuItem(value: null, child: Text('— None —')), for (final e in employees) DropdownMenuItem(value: e['id'] as String, child: Text(e['full_name'] as String))],
                      onChanged: (v) => coordinatorId = v,
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: status,
                      decoration: const InputDecoration(labelText: 'Client status'),
                      items: [for (final s in clientStatuses) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))],
                      onChanged: (v) => status = v ?? status,
                    ),
                  ),
                  gap,
                  two(field('monthly_package_amount', 'Monthly package amount (₹)', type: TextInputType.number, v: num0), field('collected_amount', 'Collected amount (₹)', type: TextInputType.number, v: num0)),
                  gap,
                  two(
                    DropdownButtonFormField<String>(
                      initialValue: freq,
                      decoration: const InputDecoration(labelText: 'Payment frequency'),
                      items: [for (final f in paymentFrequencies) DropdownMenuItem(value: f, child: Text(StatusBadge.pretty(f)))],
                      onChanged: (v) => freq = v ?? freq,
                    ),
                    field('payment_due_day', 'Payment due day of month (1–31)', type: TextInputType.number, v: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = int.tryParse(v.trim());
                      return (n == null || n < 1 || n > 31) ? '1 to 31' : null;
                    }),
                  ),
                  gap,
                  two(field('videos_per_month', 'Videos per month', type: TextInputType.number, v: int0), field('videos_per_week', 'Videos per week', type: TextInputType.number, v: int0)),
                  gap,
                  TextFormField(controller: ctrl['notes'], maxLines: 3, decoration: const InputDecoration(labelText: 'Notes')),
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
                      if (start != null && end != null && end!.isBefore(start!)) {
                        setS(() => error = 'Project end must be on or after the start date');
                        return;
                      }
                      String? s(String k) => nullIfEmpty(ctrl[k]!.text);
                      final body = <String, dynamic>{
                        'business_name': ctrl['business_name']!.text.trim(),
                        'contact_person': s('contact_person'),
                        'phone': s('phone'),
                        'whatsapp': s('whatsapp'),
                        'email': s('email'),
                        'instagram': s('instagram'),
                        'facebook': s('facebook'),
                        'business_category': s('business_category'),
                        'project_start_date': start == null ? null : ymd(start!),
                        'project_end_date': end == null ? null : ymd(end!),
                        'coordinator_id': coordinatorId,
                        'status': status,
                        'payment_frequency': freq,
                        'monthly_package_amount': double.tryParse(ctrl['monthly_package_amount']!.text.trim()) ?? 0,
                        'collected_amount': double.tryParse(ctrl['collected_amount']!.text.trim()) ?? 0,
                        'videos_per_month': int.tryParse(ctrl['videos_per_month']!.text.trim()) ?? 0,
                        'videos_per_week': int.tryParse(ctrl['videos_per_week']!.text.trim()) ?? 0,
                        'payment_due_day': int.tryParse(ctrl['payment_due_day']!.text.trim()),
                        'notes': s('notes'),
                      };
                      setS(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        editing ? await api.put('/clients/${row['id']}', body) : await api.post('/clients', body);
                        if (dc.mounted) Navigator.pop(dc, true);
                      } catch (e) {
                        setS(() {
                          busy = false;
                          error = errorText(e);
                        });
                      }
                    },
              child: Text(busy ? 'Saving…' : (editing ? 'Save changes' : 'Create client')),
            ),
          ],
        );
      });
    },
  );
  for (final c in ctrl.values) {
    c.dispose();
  }
  return saved ?? false;
}
