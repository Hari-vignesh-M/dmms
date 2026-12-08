import 'package:flutter/material.dart';

/// Brand palette — Maroon & White. Single source of truth for colors.
class AppColors {
  AppColors._();

  // Brand
  static const primary = Color(0xFF7B1E2B);
  static const primaryDark = Color(0xFF4A0F18);
  static const secondary = Color(0xFFB4747D);
  static const primaryLight = Color(0xFFF7ECEE);

  // Surfaces & text (light)
  static const background = Color(0xFFFFFFFF);
  static const backgroundAlt = Color(0xFFFBF8F8);
  static const card = Color(0xFFFFFFFF);
  static const textPrimary = Color(0xFF2A1F21);
  static const textSecondary = Color(0xFF6E6265);
  static const border = Color(0xFFEADCDF);

  // Dark mode: charcoal + warm maroon
  static const darkBackground = Color(0xFF1A1415);
  static const darkSurface = Color(0xFF251C1E);
  static const darkSurfaceHigh = Color(0xFF2F2427);
  static const darkBorder = Color(0xFF43363A);
  static const darkTextPrimary = Color(0xFFF4EEEF);
  static const darkTextSecondary = Color(0xFFB8A9AC);
  static const darkAccent = Color(0xFFD8929B); // lighter maroon/rose for contrast on charcoal

  // Status
  static const success = Color(0xFF2E7D32);
  static const inProgress = primary;
  static const warning = Color(0xFFF59E0B);
  static const danger = Color(0xFFD32F2F); // brighter than the maroon brand so errors stay distinct
  static const info = Color(0xFF1E6FB8);
  static const neutral = Color(0xFF8A8184);
}

/// Semantic status → color (Completed/Approved green, In Progress maroon, Pending amber,
/// Rejected red, Under Review blue, Cancelled grey).
class StatusColors {
  StatusColors._();

  static Color of(String status) {
    switch (status.toLowerCase().replaceAll(' ', '_')) {
      case 'completed':
      case 'approved':
      case 'delivered':
      case 'paid':
      case 'active':
      case 'available':
      case 'present':
        return AppColors.success;
      case 'in_progress':
      case 'assigned':
      case 'in_use':
      case 'probation':
        return AppColors.inProgress;
      case 'pending':
      case 'changes_requested':
      case 'partial':
      case 'lead':
      case 'paused':
      case 'on_leave':
      case 'leave':
      case 'half_day':
        return AppColors.warning;
      case 'rejected':
      case 'overdue':
      case 'damaged':
      case 'lost':
      case 'terminated':
      case 'absent':
        return AppColors.danger;
      case 'under_review':
      case 'internal_review':
      case 'client_review':
        return AppColors.info;
      case 'cancelled':
      case 'inactive':
      case 'resigned':
        return AppColors.neutral;
      default:
        return AppColors.secondary;
    }
  }
}
