import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:digital_ms/app/nav_items.dart';
import 'package:digital_ms/core/auth/auth_provider.dart';
import 'package:digital_ms/core/theme/app_colors.dart';
import 'package:digital_ms/core/theme/app_theme.dart';
import 'package:digital_ms/core/widgets/basics.dart';
import 'package:digital_ms/features/access/permission_matrix.dart';

void main() {
  group('permissions & navigation', () {
    test('super admin sees every module', () {
      final auth = AuthProvider.fake(superAdmin: true);
      expect(visibleNav(auth).length, allNavItems.length);
      expect(auth.can('payroll', 'delete'), isTrue);
    });

    test('sidebar shows only permitted modules', () {
      final auth = AuthProvider.fake(superAdmin: false, perms: {'dashboard:view', 'clients:view', 'clients:edit'});
      expect(visibleNav(auth).map((n) => n.module), ['dashboard', 'clients']);
      expect(auth.can('clients', 'edit'), isTrue);
      expect(auth.can('clients', 'delete'), isFalse);
      expect(auth.can('employees', 'view'), isFalse);
    });

    test('user with no permissions sees an empty sidebar', () {
      expect(visibleNav(AuthProvider.fake(superAdmin: false)), isEmpty);
    });
  });

  group('theme', () {
    test('uses brand maroon and Open Sans', () {
      final t = AppTheme.light;
      expect(t.colorScheme.primary, AppColors.primary);
      expect(t.textTheme.bodyMedium?.fontFamily, contains('OpenSans'));
    });

    test('dark theme is charcoal', () {
      expect(AppTheme.dark.scaffoldBackgroundColor, AppColors.darkBackground);
    });

    test('status colors follow the spec', () {
      expect(StatusColors.of('completed'), AppColors.success);
      expect(StatusColors.of('in_progress'), AppColors.primary);
      expect(StatusColors.of('pending'), AppColors.warning);
      expect(StatusColors.of('rejected'), AppColors.danger);
      expect(StatusColors.of('under_review'), AppColors.info);
      expect(StatusColors.of('cancelled'), AppColors.neutral);
    });
  });

  testWidgets('permission matrix toggles a cell', (tester) async {
    final selected = <String>{'clients:view'};
    String? changed;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: PermissionMatrix(
          modules: const [
            {'key': 'clients', 'name': 'Clients'}
          ],
          selected: selected,
          onChanged: (k, v) => changed = '$k=$v',
        ),
      ),
    ));
    expect(find.text('Clients'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).at(1)); // "create"
    expect(changed, 'clients:create=true');
  });

  testWidgets('status badge prettifies text', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const Scaffold(body: StatusBadge('in_progress'))));
    expect(find.text('In Progress'), findsOneWidget);
  });
}
