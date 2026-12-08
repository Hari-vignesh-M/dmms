import 'package:flutter/material.dart';
import '../core/auth/auth_provider.dart';

class NavItem {
  const NavItem(this.label, this.route, this.icon, this.module);
  final String label;
  final String route;
  final IconData icon;
  final String module; // permission module key (needs "view")
}

/// Every navigable module. New phases just append here + add a route.
const allNavItems = <NavItem>[
  NavItem('Dashboard', '/dashboard', Icons.space_dashboard_outlined, 'dashboard'),
  NavItem('Clients', '/clients', Icons.business_center_outlined, 'clients'),
  NavItem('Projects', '/projects', Icons.folder_copy_outlined, 'projects'),
  NavItem('Videos', '/videos', Icons.movie_filter_outlined, 'videos'),
  NavItem('Cameraman', '/cameraman', Icons.videocam_outlined, 'cameraman'),
  NavItem('Video Editing', '/editing', Icons.edit_note_outlined, 'editing'),
  NavItem('Delivery', '/delivery', Icons.local_shipping_outlined, 'delivery'),
  NavItem('Coordinator', '/coordinator', Icons.support_agent_outlined, 'coordinator'),
  NavItem('Meta Marketing', '/meta', Icons.campaign_outlined, 'meta'),
  NavItem('Equipment', '/equipment', Icons.camera_alt_outlined, 'equipment'),
  NavItem('Accounts', '/accounts', Icons.account_balance_wallet_outlined, 'accounts'),
  NavItem('Payroll', '/payroll', Icons.payments_outlined, 'payroll'),
  NavItem('My Payslips', '/payslips', Icons.receipt_long_outlined, 'payslips'),
  NavItem('Reports', '/reports', Icons.assessment_outlined, 'reports'),
  NavItem('Attendance', '/attendance', Icons.fingerprint, 'attendance'),
  NavItem('Leave & Permission', '/leave', Icons.event_available_outlined, 'leave'),
  NavItem('Employees', '/employees', Icons.groups_outlined, 'employees'),
  NavItem('Departments', '/departments', Icons.account_tree_outlined, 'departments'),
  NavItem('Roles & Permissions', '/access', Icons.admin_panel_settings_outlined, 'roles_permissions'),
  NavItem('Audit Logs', '/audit', Icons.history_outlined, 'audit_logs'),
  NavItem('Settings', '/settings', Icons.tune_outlined, 'settings'),
];

/// The sidebar shows only what this user may view.
List<NavItem> visibleNav(AuthProvider auth) => allNavItems.where((n) => auth.canView(n.module)).toList();
