import 'package:intl/intl.dart';

final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _inr2 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

String money(num? v, {bool decimals = false}) => v == null ? '—' : (decimals ? _inr2 : _inr).format(v);

String dateText(dynamic iso) {
  if (iso == null || iso.toString().isEmpty) return '—';
  final d = DateTime.tryParse(iso.toString());
  return d == null ? '—' : DateFormat('dd MMM yyyy').format(d.toLocal());
}

String dateTimeText(dynamic iso) {
  final d = DateTime.tryParse(iso?.toString() ?? '');
  return d == null ? '—' : DateFormat('dd MMM yyyy, hh:mm a').format(d.toLocal());
}

String ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

String? nullIfEmpty(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();

/// 490 → "8h 10m"
String minutesText(num? m) {
  if (m == null) return '—';
  final v = m.round();
  if (v <= 0) return '0m';
  final h = v ~/ 60, r = v % 60;
  return h == 0 ? '${r}m' : (r == 0 ? '${h}h' : '${h}h ${r}m');
}

/// Clock time for an instant, shown in the company's configured UTC offset (not the device's).
String clockText(dynamic iso, int offsetMinutes) {
  final d = DateTime.tryParse(iso?.toString() ?? '');
  if (d == null) return '—';
  return DateFormat('hh:mm a').format(d.toUtc().add(Duration(minutes: offsetMinutes)));
}

/// Builds an ISO timestamp for a local wall-clock time in the company's offset, e.g. 2026-06-10T09:00:00+05:30.
String isoAtOffset(DateTime day, TimeOfDayLike t, int offsetMinutes) {
  final sign = offsetMinutes < 0 ? '-' : '+';
  final a = offsetMinutes.abs();
  final hh = (a ~/ 60).toString().padLeft(2, '0'), mm = (a % 60).toString().padLeft(2, '0');
  final h = t.hour.toString().padLeft(2, '0'), m = t.minute.toString().padLeft(2, '0');
  return '${ymd(day)}T$h:$m:00$sign$hh:$mm';
}

/// Minimal hour/minute holder so formatters stay independent of Flutter's TimeOfDay.
class TimeOfDayLike {
  const TimeOfDayLike(this.hour, this.minute);
  final int hour;
  final int minute;
}
