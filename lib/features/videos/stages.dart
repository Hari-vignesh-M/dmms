import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

/// The 11 production stages, in order.
const videoStages = <String>[
  'planning',
  'shoot_scheduled',
  'shooting_in_progress',
  'raw_footage_uploaded',
  'editing_assigned',
  'editing_in_progress',
  'internal_review',
  'client_review',
  'changes_requested',
  'approved',
  'delivered',
];

const stageLabels = <String, String>{
  'planning': 'Planning',
  'shoot_scheduled': 'Shoot Scheduled',
  'shooting_in_progress': 'Shooting In Progress',
  'raw_footage_uploaded': 'Raw Footage Uploaded',
  'editing_assigned': 'Editing Assigned',
  'editing_in_progress': 'Editing In Progress',
  'internal_review': 'Internal Review',
  'client_review': 'Client Review',
  'changes_requested': 'Changes Requested',
  'approved': 'Approved',
  'delivered': 'Delivered',
};

String stageLabel(String s) => stageLabels[s] ?? s;

Color stageColor(String s) {
  switch (s) {
    case 'delivered':
    case 'approved':
      return AppColors.success;
    case 'internal_review':
    case 'client_review':
      return AppColors.info;
    case 'changes_requested':
      return AppColors.danger;
    case 'planning':
    case 'shoot_scheduled':
      return AppColors.warning;
    default:
      return AppColors.primary;
  }
}

/// Assignment roles on a video.
const assignmentRoles = {'cameraman': 'Cameraman', 'editor': 'Editor', 'coordinator': 'Coordinator'};

String? assignee(Map<String, dynamic> video, String role) {
  final names = [for (final a in (video['assignments'] as List? ?? [])) if (a['role'] == role) (a['employee'] as Map)['full_name'] as String];
  return names.isEmpty ? null : names.join(', ');
}

bool isOverdue(Map<String, dynamic> video) {
  final due = DateTime.tryParse(video['editing_deadline'] as String? ?? '') ?? DateTime.tryParse(video['expected_delivery_date'] as String? ?? '');
  if (due == null || ['approved', 'delivered'].contains(video['stage'])) return false;
  final now = DateTime.now();
  return due.isBefore(DateTime(now.year, now.month, now.day));
}
