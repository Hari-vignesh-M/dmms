import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../../core/widgets/basics.dart';

/// Business rules that used to be hard-coded: working day, overtime, permission allowance and deductions.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Map<String, dynamic>? _data;
  List<Map<String, dynamic>> _depts = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final api = context.read<ApiClient>();
      final r = await Future.wait([api.get('/settings'), Lookups(api).departments()]);
      if (mounted) setState(() { _data = r[0] as Map<String, dynamic>; _depts = r[1] as List<Map<String, dynamic>>; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    final d = _data;
    if (d == null) return const LoadingView();
    final canEdit = context.watch<AuthProvider>().can('settings', 'edit');
    return ListView(padding: const EdgeInsets.all(24), children: [
      const PageHeader(title: 'Settings', subtitle: 'Company rules for attendance, overtime, leave and permission. Changes apply from the next record and are written to the audit log.'),
      LayoutBuilder(builder: (context, c) {
        final two = c.maxWidth >= 1100;
        final a = AttendanceRulesCard(initial: d['attendance'] as Map<String, dynamic>, departments: _depts, canEdit: canEdit);
        final l = LeaveRulesCard(initial: d['leave'] as Map<String, dynamic>, canEdit: canEdit);
        return two ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 16), Expanded(child: l)]) : Column(children: [a, const SizedBox(height: 16), l]);
      }),
    ]);
  }
}

num? _parse(TextEditingController c) => num.tryParse(c.text.trim());

String? _req(String? v, {num? min, num? max}) {
  final n = num.tryParse((v ?? '').trim());
  if (n == null) return 'Enter a number';
  if (min != null && n < min) return 'At least $min';
  if (max != null && n > max) return 'At most $max';
  return null;
}

String _fmt(num n) => n == n.roundToDouble() ? n.toInt().toString() : n.toString();

class AttendanceRulesCard extends StatefulWidget {
  const AttendanceRulesCard({super.key, required this.initial, required this.departments, required this.canEdit});
  final Map<String, dynamic> initial;
  final List<Map<String, dynamic>> departments;
  final bool canEdit;

  @override
  State<AttendanceRulesCard> createState() => _AttendanceRulesCardState();
}

class _AttendanceRulesCardState extends State<AttendanceRulesCard> {
  final _key = GlobalKey<FormState>();
  late final _hours = TextEditingController(text: '${(widget.initial['standard_minutes'] as num) ~/ 60}');
  late final _mins = TextEditingController(text: '${(widget.initial['standard_minutes'] as num) % 60}');
  late final _rate = TextEditingController(text: _fmt(widget.initial['overtime_rate_per_hour'] as num));
  late final _round = TextEditingController(text: _fmt(widget.initial['overtime_rounding_minutes'] as num));
  late final _minOt = TextEditingController(text: _fmt(widget.initial['overtime_min_minutes'] as num));
  late final _start = TextEditingController(text: widget.initial['work_start_time'] as String);
  late final _grace = TextEditingController(text: _fmt(widget.initial['late_grace_minutes'] as num));
  late final _offset = TextEditingController(text: _fmt(widget.initial['utc_offset_minutes'] as num));
  late bool _enabled = widget.initial['overtime_enabled'] as bool;
  late String _mode = widget.initial['overtime_rounding_mode'] as String;
  late final Set<String> _excluded = {for (final x in (widget.initial['overtime_excluded_department_ids'] as List)) x as String};
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_hours, _mins, _rate, _round, _minOt, _start, _grace, _offset]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_key.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await context.read<ApiClient>().put('/settings/attendance', {
        'standard_minutes': _parse(_hours)!.toInt() * 60 + _parse(_mins)!.toInt(),
        'overtime_enabled': _enabled,
        'overtime_rate_per_hour': _parse(_rate),
        'overtime_rounding_minutes': _parse(_round)!.toInt(),
        'overtime_rounding_mode': _mode,
        'overtime_min_minutes': _parse(_minOt)!.toInt(),
        'overtime_excluded_department_ids': _excluded.toList(),
        'work_start_time': _start.text.trim(),
        'late_grace_minutes': _parse(_grace)!.toInt(),
        'utc_offset_minutes': _parse(_offset)!.toInt(),
      });
      if (mounted) showMessage(context, 'Attendance & overtime rules saved');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final e = widget.canEdit;
    Widget f(TextEditingController c, String label, {String? helper, String? Function(String?)? validator, TextInputType type = TextInputType.number}) =>
        TextFormField(controller: c, enabled: e, keyboardType: type, decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 2), validator: validator ?? (v) => _req(v, min: 0));
    return AppCard(
      child: Form(
        key: _key,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Attendance & overtime', style: t.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Overtime counts only after the standard working day.', style: t.textTheme.bodySmall),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: f(_hours, 'Standard day · hours', validator: (v) => _req(v, min: 1, max: 16))),
            const SizedBox(width: 12),
            Expanded(child: f(_mins, 'minutes', validator: (v) => _req(v, min: 0, max: 59))),
          ]),
          const SizedBox(height: 14),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: _enabled, onChanged: e ? (v) => setState(() => _enabled = v) : null, title: const Text('Pay overtime')),
          f(_rate, 'Overtime rate per hour (₹)', validator: (v) => _req(v, min: 0, max: 100000)),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: f(_round, 'Rounding step (minutes)', helper: '1 = pay exact minutes', validator: (v) => _req(v, min: 1, max: 60))),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _mode,
                decoration: const InputDecoration(labelText: 'Rounding'),
                items: const [DropdownMenuItem(value: 'floor', child: Text('Round down')), DropdownMenuItem(value: 'nearest', child: Text('Nearest')), DropdownMenuItem(value: 'ceil', child: Text('Round up'))],
                onChanged: e ? (v) => _mode = v ?? _mode : null,
              ),
            ),
          ]),
          const SizedBox(height: 14),
          f(_minOt, 'Minimum overtime to count (minutes)', helper: 'Overtime below this is ignored', validator: (v) => _req(v, min: 0, max: 480)),
          const SizedBox(height: 14),
          Text('Departments not eligible for overtime', style: t.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final d in widget.departments)
              FilterChip(label: Text(d['name'] as String), selected: _excluded.contains(d['id']), onSelected: e ? (v) => setState(() => v ? _excluded.add(d['id'] as String) : _excluded.remove(d['id'])) : null),
            if (widget.departments.isEmpty) Text('No departments yet', style: t.textTheme.bodySmall),
          ]),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: f(_start, 'Work start time (HH:MM)', type: TextInputType.datetime, validator: (v) => RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch((v ?? '').trim()) ? null : 'Use HH:MM, e.g. 09:00')),
            const SizedBox(width: 12),
            Expanded(child: f(_grace, 'Late grace (minutes)', validator: (v) => _req(v, min: 0, max: 240))),
          ]),
          const SizedBox(height: 14),
          f(_offset, 'Company time zone offset (minutes from UTC)', helper: '330 = India (UTC+5:30). Used for check-in times and the working date.', validator: (v) => _req(v, min: -720, max: 840)),
          if (e) ...[
            const SizedBox(height: 18),
            Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: _saving ? null : _save, icon: const Icon(Icons.save_outlined), label: Text(_saving ? 'Saving…' : 'Save rules'))),
          ],
        ]),
      ),
    );
  }
}

class LeaveRulesCard extends StatefulWidget {
  const LeaveRulesCard({super.key, required this.initial, required this.canEdit});
  final Map<String, dynamic> initial;
  final bool canEdit;

  @override
  State<LeaveRulesCard> createState() => _LeaveRulesCardState();
}

class _LeaveRulesCardState extends State<LeaveRulesCard> {
  final _key = GlobalKey<FormState>();
  late final _days = TextEditingController(text: _fmt(widget.initial['casual_leave_days_per_request'] as num));
  late final _allow = TextEditingController(text: _fmt(widget.initial['monthly_permission_hours'] as num));
  late final _per = TextEditingController(text: _fmt(widget.initial['permission_hours_per_request'] as num));
  late final _wd = TextEditingController(text: _fmt(widget.initial['working_days_per_month'] as num));
  late final _fixed = TextEditingController(text: _fmt((widget.initial['permission_excess_deduction'] as Map)['fixed_amount'] as num));
  late String _mode = (widget.initial['permission_excess_deduction'] as Map)['mode'] as String;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_days, _allow, _per, _wd, _fixed]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_key.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await context.read<ApiClient>().put('/settings/leave', {
        'casual_leave_days_per_request': _parse(_days)!.toInt(),
        'monthly_permission_hours': _parse(_allow),
        'permission_hours_per_request': _parse(_per),
        'working_days_per_month': _parse(_wd)!.toInt(),
        'permission_excess_deduction': {'mode': _mode, 'fixed_amount': _mode == 'fixed' ? _parse(_fixed) : 0},
      });
      if (mounted) showMessage(context, 'Leave & permission rules saved');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final e = widget.canEdit;
    Widget f(TextEditingController c, String label, {String? helper, String? Function(String?)? validator}) =>
        TextFormField(controller: c, enabled: e, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 2), validator: validator);
    return AppCard(
      child: Form(
        key: _key,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Leave & hourly permission', style: t.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Approved permission beyond the monthly allowance triggers a salary deduction.', style: t.textTheme.bodySmall),
          const SizedBox(height: 16),
          f(_days, 'Casual leave days per request', validator: (v) => _req(v, min: 1, max: 5)),
          const SizedBox(height: 14),
          f(_per, 'Permission hours per request', validator: (v) => _req(v, min: 0.5, max: 8)),
          const SizedBox(height: 14),
          f(_allow, 'Monthly permission allowance (hours)', helper: 'Tracked per employee, per calendar month', validator: (v) => _req(v, min: 0, max: 40)),
          const SizedBox(height: 18),
          DropdownButtonFormField<String>(
            initialValue: _mode,
            decoration: const InputDecoration(labelText: 'Deduction when allowance is exceeded'),
            items: const [
              DropdownMenuItem(value: 'half_day', child: Text('Half a day of pay (per request)')),
              DropdownMenuItem(value: 'half_month', child: Text('Half of the monthly salary')),
              DropdownMenuItem(value: 'fixed', child: Text('Fixed amount (₹)')),
            ],
            onChanged: e ? (v) => setState(() => _mode = v ?? _mode) : null,
          ),
          if (_mode == 'fixed') ...[const SizedBox(height: 14), f(_fixed, 'Fixed deduction (₹)', validator: (v) => _req(v, min: 0, max: 10000000))],
          const SizedBox(height: 14),
          f(_wd, 'Working days per month (for daily pay)', helper: 'Daily pay = monthly salary ÷ this number', validator: (v) => _req(v, min: 20, max: 31)),
          if (e) ...[
            const SizedBox(height: 18),
            Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: _saving ? null : _save, icon: const Icon(Icons.save_outlined), label: Text(_saving ? 'Saving…' : 'Save rules'))),
          ],
        ]),
      ),
    );
  }
}
