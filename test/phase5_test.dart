import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:digital_ms/app/nav_items.dart';
import 'package:digital_ms/core/auth/auth_provider.dart';
import 'package:digital_ms/core/theme/app_colors.dart';
import 'package:digital_ms/core/theme/app_theme.dart';
import 'package:digital_ms/core/utils/formatters.dart';
import 'package:digital_ms/core/widgets/month_bar.dart';
import 'package:digital_ms/features/settings/settings_screen.dart';

void main() {
  test('minutes read as hours and minutes', () {
    expect(minutesText(490), '8h 10m');
    expect(minutesText(60), '1h');
    expect(minutesText(45), '45m');
    expect(minutesText(0), '0m');
    expect(minutesText(null), '—');
  });

  test('clock times use the company offset, not the device zone', () {
    // 03:30 UTC is 09:00 in IST (+330 minutes).
    expect(clockText('2026-06-10T03:30:00Z', 330), '09:00 AM');
    expect(clockText('2026-06-10T03:30:00Z', 0), '03:30 AM');
    expect(clockText(null, 330), '—');
  });

  test('manual-entry timestamps carry the company offset', () {
    final day = DateTime(2026, 6, 10);
    expect(isoAtOffset(day, const TimeOfDayLike(9, 5), 330), '2026-06-10T09:05:00+05:30');
    expect(isoAtOffset(day, const TimeOfDayLike(18, 0), -300), '2026-06-10T18:00:00-05:00');
  });

  test('month bar arithmetic crosses year boundaries', () {
    expect(MonthBar.shift('2026-01', -1), '2025-12');
    expect(MonthBar.shift('2026-12', 1), '2027-01');
  });

  test('attendance statuses have colours', () {
    expect(StatusColors.of('present'), AppColors.success);
    expect(StatusColors.of('absent'), AppColors.danger);
    expect(StatusColors.of('leave'), AppColors.warning);
  });

  test('attendance, leave and settings follow permissions', () {
    final staff = AuthProvider.fake(superAdmin: false, perms: {'attendance:view', 'leave:view'});
    expect(visibleNav(staff).map((n) => n.route), ['/attendance', '/leave']);
    final admin = AuthProvider.fake(superAdmin: false, perms: {'settings:view'});
    expect(visibleNav(admin).map((n) => n.route), ['/settings']);
  });

  testWidgets('settings are read-only without edit permission', (tester) async {
    const att = {
      'standard_minutes': 490, 'overtime_enabled': true, 'overtime_rate_per_hour': 30, 'overtime_rounding_minutes': 1,
      'overtime_rounding_mode': 'floor', 'overtime_min_minutes': 0, 'overtime_excluded_department_ids': <String>[],
      'work_start_time': '09:00', 'late_grace_minutes': 0, 'utc_offset_minutes': 330,
    };
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const Scaffold(body: SingleChildScrollView(child: AttendanceRulesCard(initial: att, departments: [], canEdit: false))),
    ));
    expect(find.text('Save rules'), findsNothing);
    expect(find.text('8'), findsOneWidget); // standard day hours
    expect(find.text('10'), findsOneWidget); // standard day minutes
  });

  testWidgets('settings can be saved with edit permission', (tester) async {
    const leave = {
      'casual_leave_days_per_request': 1, 'monthly_permission_hours': 3, 'permission_hours_per_request': 1,
      'permission_excess_deduction': {'mode': 'half_day', 'fixed_amount': 0}, 'working_days_per_month': 30,
    };
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const Scaffold(body: SingleChildScrollView(child: LeaveRulesCard(initial: leave, canEdit: true))),
    ));
    expect(find.text('Save rules'), findsOneWidget);
    expect(find.text('Half a day of pay (per request)'), findsOneWidget);
  });
}
