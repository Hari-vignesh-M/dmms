import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:digital_ms/app/nav_items.dart';
import 'package:digital_ms/core/auth/auth_provider.dart';
import 'package:digital_ms/core/theme/app_theme.dart';
import 'package:digital_ms/core/theme/app_colors.dart';
import 'package:digital_ms/features/delivery/delivery_screen.dart';
import 'package:digital_ms/features/meta/meta_screen.dart';

void main() {
  test('compact number formatting', () {
    expect(compact(950), '950');
    expect(compact(12500), '12.5K');
    expect(compact(2300000), '2.3M');
  });

  test('sidebar exposes delivery, coordinator and meta only with view access', () {
    final auth = AuthProvider.fake(superAdmin: false, perms: {'delivery:view', 'meta:view'});
    expect(visibleNav(auth).map((n) => n.route), ['/delivery', '/meta']);
    final coord = AuthProvider.fake(superAdmin: false, perms: {'coordinator:view'});
    expect(visibleNav(coord).map((n) => n.route), ['/coordinator']);
  });

  test('approval-style statuses use the spec colors', () {
    expect(StatusColors.of('under_review'), AppColors.info);
    expect(StatusColors.of('rejected'), AppColors.danger);
    expect(StatusColors.of('approved'), AppColors.success);
    expect(StatusColors.of('changes_requested'), AppColors.warning);
  });

  testWidgets('stage timeline fills segments up to the current stage', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const Scaffold(body: SizedBox(width: 330, child: StageTimeline('editing_assigned')))));
    final boxes = tester.widgetList<Container>(find.descendant(of: find.byType(StageTimeline), matching: find.byType(Container))).toList();
    expect(boxes.length, 11);
    final filled = boxes.where((c) => (c.decoration as BoxDecoration).color == AppColors.primary).length;
    expect(filled, 5); // stages 1..5 (editing_assigned is the 5th)
  });
}
