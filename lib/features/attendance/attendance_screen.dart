import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/network/lookups.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/punch_location.dart';
import '../../core/widgets/basics.dart';
import '../../core/widgets/date_field.dart';
import '../../core/widgets/month_bar.dart';
import '../../core/widgets/paged_table.dart';

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  Map<String, dynamic>? _info;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await context.read<ApiClient>().get('/attendance/today') as Map<String, dynamic>;
      if (mounted) setState(() { _info = r; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    final info = _info;
    if (info == null) return const LoadingView();
    final team = auth.can('attendance_team', 'view');
    final tabs = <(String, Widget)>[
      ('My attendance', _MyTab(info: info, onChanged: _load)),
      if (team) ('Team', _TeamTab(info: info)),
      (team ? 'Monthly report' : 'My month', _ReportTab(info: info)),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          child: Column(children: [
            PageHeader(title: 'Attendance', subtitle: 'Check in and out, review your days, and see overtime. Standard day: ${minutesText(info['standard_minutes'] as num)}.'),
            Align(alignment: Alignment.centerLeft, child: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final t in tabs) Tab(text: t.$1)])),
          ]),
        ),
        Expanded(child: TabBarView(children: [for (final t in tabs) t.$2])),
      ]),
    );
  }
}

int _offset(Map<String, dynamic> info) => (info['utc_offset_minutes'] as num).toInt();
double _rate(Map<String, dynamic> info) => (info['overtime_rate_per_hour'] as num).toDouble();

// ───────────────────────── My attendance ─────────────────────────
class _MyTab extends StatefulWidget {
  const _MyTab({required this.info, required this.onChanged});
  final Map<String, dynamic> info;
  final Future<void> Function() onChanged;

  @override
  State<_MyTab> createState() => _MyTabState();
}

class _MyTabState extends State<_MyTab> with AutomaticKeepAliveClientMixin {
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/attendance')
    ..filters['month'] = _month
    ..filters['employee_id'] = context.read<AuthProvider>().employeeId;
  String _month = MonthBar.current();
  bool _busy = false;
  Timer? _tick;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) { if (mounted) setState(() {}); });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _c.dispose();
    super.dispose();
  }

  Future<void> _punch(String what) async {
    setState(() => _busy = true);
    try {
      final api = context.read<ApiClient>();
      final where = await currentPunchLocation(); // asks for permission the first time
      await api.post('/attendance/$what', where.toJson());
      await widget.onChanged();
      _c.load();
      if (mounted) showMessage(context, what == 'check-in' ? 'Checked in. Have a good day!' : 'Checked out. See you tomorrow!');
    } catch (e) {
      if (mounted) showMessage(context, e is LocationException ? e.message : errorText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final info = widget.info;
    final off = _offset(info);
    final rate = _rate(info);
    final standard = (info['standard_minutes'] as num).toInt();
    final rec = info['record'] as Map<String, dynamic>?;
    final t = Theme.of(context);
    final inAt = rec?['check_in'] as String?;
    final outAt = rec?['check_out'] as String?;
    final onLeave = rec?['status'] == 'leave';
    final elapsed = inAt != null && outAt == null ? DateTime.now().difference(DateTime.parse(inAt)).inMinutes : 0;

    Widget stat(String label, String value) => Padding(
          padding: const EdgeInsets.only(right: 28, top: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: t.textTheme.bodySmall),
            Text(value, style: t.textTheme.titleMedium),
          ]),
        );

    return ListView(padding: const EdgeInsets.all(24), children: [
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('Today · ${dateText(info['work_date'])}', style: t.textTheme.titleMedium),
            const Spacer(),
            if (onLeave) const StatusBadge('leave', label: 'On leave') else if (outAt != null) const StatusBadge('completed', label: 'Day complete') else if (inAt != null) const StatusBadge('in_progress', label: 'Working') else const StatusBadge('pending', label: 'Not checked in'),
          ]),
          Wrap(children: [
            stat('Check-in', inAt == null ? '—' : clockText(inAt, off)),
            stat('Check-out', outAt == null ? '—' : clockText(outAt, off)),
            if (inAt != null && outAt == null) stat('Time so far', minutesText(elapsed)),
            if (inAt != null && outAt == null) stat(elapsed >= standard ? 'Overtime so far' : 'Until standard day ends', minutesText(elapsed >= standard ? elapsed - standard : standard - elapsed)),
            if (outAt != null) stat('Worked', minutesText(rec?['worked_minutes'] as num?)),
            if (outAt != null && ((rec?['overtime_minutes'] as num?) ?? 0) > 0) stat('Overtime', '${minutesText(rec?['overtime_minutes'] as num)} · ${money(((rec?['overtime_minutes'] as num) / 60) * rate, decimals: true)}'),
            if (((rec?['late_minutes'] as num?) ?? 0) > 0) stat('Late by', minutesText(rec?['late_minutes'] as num)),
          ]),
          if (rec?['check_in_lat'] != null) _PlaceLink(label: 'Checked in at', lat: rec!['check_in_lat'] as num, lng: rec['check_in_lng'] as num, accuracy: rec['check_in_accuracy_m'] as num?),
          if (rec?['check_out_lat'] != null) _PlaceLink(label: 'Checked out at', lat: rec!['check_out_lat'] as num, lng: rec['check_out_lng'] as num, accuracy: rec['check_out_accuracy_m'] as num?),
          const SizedBox(height: 16),
          if (onLeave)
            Text('You are on approved leave today.', style: t.textTheme.bodyMedium)
          else if (inAt == null)
            FilledButton.icon(onPressed: _busy ? null : () => _punch('check-in'), icon: const Icon(Icons.login), label: Text(_busy ? 'Getting your location…' : 'Check in'))
          else if (outAt == null)
            FilledButton.icon(onPressed: _busy ? null : () => _punch('check-out'), icon: const Icon(Icons.logout), label: Text(_busy ? 'Getting your location…' : 'Check out'))
          else
            Text('You are done for today.', style: t.textTheme.bodyMedium),
          const SizedBox(height: 8),
          Text('Your location is recorded when you check in or out, so allow location access when asked. Overtime is paid at ${money(rate)} per hour after ${minutesText(standard)} of work. Times are shown in the company time zone.', style: t.textTheme.bodySmall),
        ]),
      ),
      const SizedBox(height: 24),
      Row(children: [
        Expanded(child: Text('History', style: t.textTheme.titleLarge)),
        MonthBar(month: _month, onChanged: (m) { setState(() => _month = m); _c.setFilter('month', m); }),
      ]),
      const SizedBox(height: 12),
      PagedTable(controller: _c, showSearch: false, emptyMessage: 'No attendance recorded for this month', columns: _dayColumns(off, rate), mobileTitle: (r) => Text(dateText(r['work_date'])), mobileSubtitle: (r) => Text('${clockText(r['check_in'], off)} – ${clockText(r['check_out'], off)} · ${minutesText(r['worked_minutes'] as num)}')),
    ]);
  }
}

List<TableColumn> _dayColumns(int off, double rate, {bool withEmployee = false}) => [
      TableColumn('Date', (r) => Text(dateText(r['work_date']))),
      if (withEmployee) TableColumn('Employee', (r) => Text((r['employee'] as Map?)?['full_name'] as String? ?? '—')),
      TableColumn('Status', (r) => StatusBadge(r['status'] as String)),
      TableColumn('In', (r) => Text(clockText(r['check_in'], off))),
      TableColumn('Out', (r) => Text(clockText(r['check_out'], off))),
      TableColumn('Location', (r) => _LocationCell(r)),
      TableColumn('Worked', (r) => Text(r['check_out'] == null ? '—' : minutesText(r['worked_minutes'] as num))),
      TableColumn('Late', (r) => Text((r['late_minutes'] as num) > 0 ? minutesText(r['late_minutes'] as num) : '—')),
      TableColumn('Left early', (r) => Text((r['early_leave_minutes'] as num) > 0 ? minutesText(r['early_leave_minutes'] as num) : '—')),
      TableColumn('Overtime', (r) => Text((r['overtime_minutes'] as num) > 0 ? '${minutesText(r['overtime_minutes'] as num)} · ${money(((r['overtime_minutes'] as num) / 60) * rate, decimals: true)}' : '—')),
    ];

Future<void> _openMap(BuildContext context, num lat, num lng) async {
  final ok = await launchUrl(mapsUri(lat, lng), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showMessage(context, 'Could not open the map. Position: ${coordinatesText(lat, lng)}', error: true);
}

/// "Checked in at 12.97160, 77.59460 (±18 m)  [Open map]" line on today's card.
class _PlaceLink extends StatelessWidget {
  const _PlaceLink({required this.label, required this.lat, required this.lng, this.accuracy});
  final String label;
  final num lat, lng;
  final num? accuracy;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
          const Icon(Icons.place_outlined, size: 18),
          Text('$label ${coordinatesText(lat, lng, accuracy)}', style: Theme.of(context).textTheme.bodyMedium),
          TextButton(onPressed: () => _openMap(context, lat, lng), child: const Text('Open map')),
        ]),
      );
}

/// History column: a pin for where they checked in and one for where they checked out.
class _LocationCell extends StatelessWidget {
  const _LocationCell(this.row);
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    Widget pin(String label, String prefix, IconData icon) {
      final lat = row['${prefix}_lat'] as num?, lng = row['${prefix}_lng'] as num?;
      if (lat == null || lng == null) return const SizedBox.shrink();
      return IconButton(
        tooltip: '$label: ${coordinatesText(lat, lng, row['${prefix}_accuracy_m'] as num?)}',
        visualDensity: VisualDensity.compact,
        icon: Icon(icon, size: 20),
        onPressed: () => _openMap(context, lat, lng),
      );
    }

    final hasAny = row['check_in_lat'] != null || row['check_out_lat'] != null;
    if (!hasAny) return const Text('—');
    return Row(mainAxisSize: MainAxisSize.min, children: [pin('Check-in', 'check_in', Icons.login), pin('Check-out', 'check_out', Icons.logout)]);
  }
}

// ───────────────────────── Team ─────────────────────────
class _TeamTab extends StatefulWidget {
  const _TeamTab({required this.info});
  final Map<String, dynamic> info;

  @override
  State<_TeamTab> createState() => _TeamTabState();
}

class _TeamTabState extends State<_TeamTab> with AutomaticKeepAliveClientMixin {
  DateTime _day = DateTime.now();
  late final PagedController _c = PagedController(context.read<ApiClient>(), '/attendance', pageSize: 25)..filters['date'] = ymd(_day);

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _edit([Map<String, dynamic>? row]) async {
    if (await showManualAttendance(context, _offset(widget.info), row: row, day: _day)) _c.load();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final auth = context.watch<AuthProvider>();
    final canEdit = auth.can('attendance_team', 'edit');
    final off = _offset(widget.info);
    return ListView(padding: const EdgeInsets.all(24), children: [
      Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(width: 220, child: DateField(label: 'Date', value: _day, lastDate: DateTime.now(), onChanged: (d) { setState(() => _day = d); _c.setFilter('date', ymd(d)); })),
        if (canEdit) FilledButton.icon(onPressed: _edit, icon: const Icon(Icons.edit_calendar_outlined), label: const Text('Manual entry')),
      ]),
      const SizedBox(height: 16),
      PagedTable(
        controller: _c,
        showSearch: false,
        emptyMessage: 'No attendance recorded on this day',
        columns: _dayColumns(off, _rate(widget.info), withEmployee: true).where((c) => c.label != 'Date').toList(),
        mobileTitle: (r) => Text((r['employee'] as Map?)?['full_name'] as String? ?? '—'),
        mobileSubtitle: (r) => Text('${StatusBadge.pretty(r['status'] as String)} · ${clockText(r['check_in'], off)} – ${clockText(r['check_out'], off)}'),
        rowActions: canEdit ? (r) => IconButton(tooltip: 'Correct entry', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _edit(r)) : null,
      ),
    ]);
  }
}

TimeOfDay? _toTod(dynamic iso, int off) {
  final d = DateTime.tryParse(iso?.toString() ?? '');
  if (d == null) return null;
  final l = d.toUtc().add(Duration(minutes: off));
  return TimeOfDay(hour: l.hour, minute: l.minute);
}

/// Manager correction / manual entry. Returns true when saved.
Future<bool> showManualAttendance(BuildContext context, int off, {Map<String, dynamic>? row, required DateTime day}) async {
  final api = context.read<ApiClient>();
  List<Map<String, dynamic>> emps;
  try {
    emps = await Lookups(api).employees();
  } catch (e) {
    if (context.mounted) showMessage(context, errorText(e), error: true);
    return false;
  }
  if (!context.mounted) return false;
  String? emp = row?['employee_id'] as String?;
  DateTime date = row == null ? day : DateTime.parse(row['work_date'] as String);
  TimeOfDay? tin = _toTod(row?['check_in'], off), tout = _toTod(row?['check_out'], off);
  String status = (row?['status'] as String?) ?? 'present';
  final note = TextEditingController();
  final key = GlobalKey<FormState>();

  Widget timeField(StateSetter setS, String label, TimeOfDay? v, ValueChanged<TimeOfDay?> set) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final p = await showTimePicker(context: context, initialTime: v ?? const TimeOfDay(hour: 9, minute: 0));
          if (p != null) setS(() => set(p));
        },
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, suffixIcon: v == null ? const Icon(Icons.schedule, size: 18) : IconButton(icon: const Icon(Icons.close, size: 18), tooltip: 'Clear', onPressed: () => setS(() => set(null)))),
          child: Text(v == null ? '—' : v.format(context)),
        ),
      );

  final ok = await showDialog<bool>(
    context: context,
    builder: (dc) {
      String? error;
      return StatefulBuilder(
        builder: (dc, setS) => AlertDialog(
          title: Text(row == null ? 'Manual attendance entry' : 'Correct attendance'),
          content: SizedBox(
            width: 460,
            child: Form(
              key: key,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  DropdownButtonFormField<String>(initialValue: emp, isExpanded: true, decoration: const InputDecoration(labelText: 'Employee *'), items: [for (final e in emps) DropdownMenuItem(value: e['id'] as String, child: Text('${e['full_name']}'))], onChanged: row == null ? (v) => emp = v : null, validator: (v) => v == null ? 'Required' : null),
                  const SizedBox(height: 14),
                  DateField(label: 'Date', value: date, lastDate: DateTime.now(), onChanged: row == null ? (d) => setS(() => date = d) : (_) {}),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(initialValue: status, decoration: const InputDecoration(labelText: 'Status'), items: [for (final s in const ['present', 'absent', 'leave', 'half_day', 'holiday']) DropdownMenuItem(value: s, child: Text(StatusBadge.pretty(s)))], onChanged: (v) => status = v ?? status),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(child: timeField(setS, 'Check-in', tin, (v) => tin = v)),
                    const SizedBox(width: 12),
                    Expanded(child: timeField(setS, 'Check-out', tout, (v) => tout = v)),
                  ]),
                  const SizedBox(height: 14),
                  TextFormField(controller: note, maxLength: 300, decoration: const InputDecoration(labelText: 'Reason for change', helperText: 'Recorded in the audit log')),
                  if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: TextStyle(color: Theme.of(dc).colorScheme.error))),
                ]),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (!key.currentState!.validate()) return;
                if (tin != null && tout != null && (tout!.hour * 60 + tout!.minute) <= (tin!.hour * 60 + tin!.minute)) {
                  setS(() => error = 'Check-out must be after check-in');
                  return;
                }
                try {
                  await api.post('/attendance/manual', {
                    'employee_id': emp,
                    'work_date': ymd(date),
                    'check_in': tin == null ? null : isoAtOffset(date, TimeOfDayLike(tin!.hour, tin!.minute), off),
                    'check_out': tout == null ? null : isoAtOffset(date, TimeOfDayLike(tout!.hour, tout!.minute), off),
                    'status': status,
                    'note': ?nullIfEmpty(note.text),
                  });
                  if (dc.mounted) Navigator.pop(dc, true);
                } catch (e) {
                  setS(() => error = errorText(e));
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );
    },
  );
  note.dispose();
  return ok ?? false;
}

// ───────────────────────── Monthly report ─────────────────────────
class _ReportTab extends StatefulWidget {
  const _ReportTab({required this.info});
  final Map<String, dynamic> info;

  @override
  State<_ReportTab> createState() => _ReportTabState();
}

class _ReportTabState extends State<_ReportTab> with AutomaticKeepAliveClientMixin {
  String _month = MonthBar.current();
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await context.read<ApiClient>().get('/attendance/report', query: {'month': _month}) as Map<String, dynamic>;
      _items = (r['items'] as List).cast<Map<String, dynamic>>();
      _error = null;
    } catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = Theme.of(context);
    final totalOt = _items.fold<double>(0, (s, x) => s + (x['overtime_amount'] as num).toDouble());
    return ListView(padding: const EdgeInsets.all(24), children: [
      Row(children: [
        Expanded(child: Text('Overtime is shown as hours and as an amount at ${money(_rate(widget.info))}/hour.', style: t.textTheme.bodySmall)),
        MonthBar(month: _month, onChanged: (m) { _month = m; _load(); }),
      ]),
      const SizedBox(height: 12),
      if (_loading) const LoadingView() else if (_error != null) ErrorView(message: _error!, onRetry: _load) else if (_items.isEmpty)
        const AppCard(child: EmptyView(message: 'No employees to report on'))
      else
        AppCard(
          padding: EdgeInsets.zero,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: MediaQuery.sizeOf(context).width - 340),
              child: DataTable(
                headingRowHeight: 48,
                columns: const [
                  DataColumn(label: Text('Employee')),
                  DataColumn(label: Text('Present'), numeric: true),
                  DataColumn(label: Text('Leave'), numeric: true),
                  DataColumn(label: Text('Late days'), numeric: true),
                  DataColumn(label: Text('Early exits'), numeric: true),
                  DataColumn(label: Text('Worked')),
                  DataColumn(label: Text('Overtime')),
                  DataColumn(label: Text('Overtime ₹'), numeric: true),
                  DataColumn(label: Text('Permission hrs'), numeric: true),
                ],
                rows: [
                  for (final x in _items)
                    DataRow(cells: [
                      DataCell(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [Text(x['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)), if (x['department'] != null) Text(x['department'] as String, style: t.textTheme.bodySmall)])),
                      DataCell(Text('${x['days_present']}')),
                      DataCell(Text('${x['leave_days']}')),
                      DataCell(Text('${x['late_days']}')),
                      DataCell(Text('${x['early_leave_days']}')),
                      DataCell(Text(minutesText(x['worked_minutes'] as num))),
                      DataCell(Text(minutesText(x['overtime_minutes'] as num))),
                      DataCell(Text(money(x['overtime_amount'] as num, decimals: true))),
                      DataCell(Text('${x['permission_hours']}')),
                    ]),
                ],
              ),
            ),
          ),
        ),
      if (!_loading && _error == null && _items.length > 1) Padding(padding: const EdgeInsets.only(top: 12), child: Text('Total overtime payable this month: ${money(totalOt, decimals: true)}', style: t.textTheme.titleSmall)),
    ]);
  }
}
