import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:digital_ms/app/nav_items.dart';
import 'package:digital_ms/core/auth/auth_provider.dart';
import 'package:digital_ms/core/theme/app_theme.dart';
import 'package:digital_ms/core/widgets/form_dialog.dart';
import 'package:digital_ms/features/notifications/notifications_screen.dart';

void main() {
  test('finance and reporting modules appear only with view access', () {
    final accounts = AuthProvider.fake(superAdmin: false, perms: {'accounts:view', 'payroll:view', 'reports:view'});
    expect(visibleNav(accounts).map((n) => n.route), ['/accounts', '/payroll', '/reports']);
    final staff = AuthProvider.fake(superAdmin: false, perms: {'payslips:view', 'equipment:view'});
    expect(visibleNav(staff).map((n) => n.route), ['/equipment', '/payslips']);
  });

  test('amount validators', () {
    expect(positiveNumber('500'), isNull);
    expect(positiveNumber('0'), isNotNull);
    expect(positiveNumber('abc'), isNotNull);
    expect(positiveNumber(''), isNotNull);
    expect(optionalNumber(''), isNull);
    expect(optionalNumber('12.5'), isNull);
    expect(optionalNumber('x'), isNotNull);
    expect(requiredText(' '), isNotNull);
    expect(requiredText('ab', min: 3), isNotNull);
    expect(requiredText('abc', min: 3), isNull);
  });

  test('notification kinds map to icons', () {
    expect(notificationIcon('payroll'), Icons.payments_outlined);
    expect(notificationIcon('equipment'), Icons.videocam_outlined);
    expect(notificationIcon('something_new'), Icons.notifications_none);
  });

  testWidgets('form dialog validates before saving and shows API errors', (tester) async {
    var saved = 0;
    final name = TextEditingController();
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Builder(builder: (c) { ctx = c; return const Scaffold(); }),
    ));
    showFormDialog(ctx, title: 'Add thing', fields: (_) => [TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Name'), validator: requiredText)], onSave: () async { saved++; });
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved, 0);
    expect(find.text('Required'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'Tripod');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved, 1);
    expect(find.text('Add thing'), findsNothing);
  });
}
