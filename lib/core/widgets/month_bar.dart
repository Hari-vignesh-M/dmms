import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// "‹  June 2026  ›" selector. [month] is "yyyy-MM"; the future is not selectable.
class MonthBar extends StatelessWidget {
  const MonthBar({super.key, required this.month, required this.onChanged});
  final String month;
  final ValueChanged<String> onChanged;

  static String current() => DateFormat('yyyy-MM').format(DateTime.now());

  static String shift(String month, int by) {
    final p = month.split('-');
    final d = DateTime(int.parse(p[0]), int.parse(p[1]) + by);
    return DateFormat('yyyy-MM').format(d);
  }

  @override
  Widget build(BuildContext context) {
    final p = month.split('-');
    final label = DateFormat('MMMM yyyy').format(DateTime(int.parse(p[0]), int.parse(p[1])));
    final canNext = month.compareTo(current()) < 0;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(tooltip: 'Previous month', icon: const Icon(Icons.chevron_left), onPressed: () => onChanged(shift(month, -1))),
      SizedBox(width: 140, child: Text(label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
      IconButton(tooltip: 'Next month', icon: const Icon(Icons.chevron_right), onPressed: canNext ? () => onChanged(shift(month, 1)) : null),
    ]);
  }
}
