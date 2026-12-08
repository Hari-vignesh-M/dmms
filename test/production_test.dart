import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:digital_ms/app/nav_items.dart';
import 'package:digital_ms/core/auth/auth_provider.dart';
import 'package:digital_ms/core/theme/app_colors.dart';
import 'package:digital_ms/features/videos/stages.dart';

void main() {
  test('11 stages in the specified order with labels', () {
    expect(videoStages.length, 11);
    expect(videoStages.first, 'planning');
    expect(videoStages.last, 'delivered');
    expect(videoStages.every(stageLabels.containsKey), isTrue);
  });

  test('stage colors', () {
    expect(stageColor('delivered'), AppColors.success);
    expect(stageColor('changes_requested'), AppColors.danger);
    expect(stageColor('client_review'), AppColors.info);
  });

  test('assignee lists names for a role', () {
    final v = {
      'assignments': [
        {'role': 'editor', 'employee': {'full_name': 'Asha'}},
        {'role': 'editor', 'employee': {'full_name': 'Bala'}},
        {'role': 'cameraman', 'employee': {'full_name': 'Chitra'}},
      ]
    };
    expect(assignee(v, 'editor'), 'Asha, Bala');
    expect(assignee(v, 'coordinator'), isNull);
  });

  test('overdue only for unfinished videos with a past date', () {
    expect(isOverdue({'stage': 'editing_in_progress', 'editing_deadline': '2020-01-01'}), isTrue);
    expect(isOverdue({'stage': 'delivered', 'editing_deadline': '2020-01-01'}), isFalse);
    expect(isOverdue({'stage': 'planning', 'expected_delivery_date': '2999-01-01'}), isFalse);
    expect(isOverdue({'stage': 'planning'}), isFalse);
  });

  test('sidebar shows production modules only when permitted', () {
    final auth = AuthProvider.fake(superAdmin: false, perms: {'videos:view', 'cameraman:view'});
    expect(visibleNav(auth).map((n) => n.route), ['/videos', '/cameraman']);
    expect(Icons.movie_filter_outlined, isNotNull);
  });
}
