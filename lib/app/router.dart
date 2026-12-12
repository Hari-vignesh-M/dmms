import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../core/auth/auth_provider.dart';
import '../core/widgets/basics.dart';
import '../features/access/access_screen.dart';
import '../features/accounts/accounts_screen.dart';
import '../features/attendance/attendance_screen.dart';
import '../features/equipment/equipment_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/payroll/payroll_screen.dart';
import '../features/payroll/payslips_screen.dart';
import '../features/reports/reports_screen.dart';
import '../features/audit/audit_screen.dart';
import '../features/leave/leave_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/profile_screen.dart';
import '../features/auth/set_password_screen.dart';
import '../features/clients/client_detail_screen.dart';
import '../features/clients/clients_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/employees/employee_detail_screen.dart';
import '../features/employees/employees_screen.dart';
import '../features/cameraman/shoots_screen.dart';
import '../features/coordinator/coordinator_screen.dart';
import '../features/delivery/delivery_screen.dart';
import '../features/editing/editing_screen.dart';
import '../features/meta/meta_screen.dart';
import '../features/org/departments_screen.dart';
import '../features/projects/projects_screen.dart';
import '../features/videos/video_detail_screen.dart';
import '../features/videos/videos_screen.dart';
import 'app_shell.dart';

GoRouter buildRouter(AuthProvider auth) {
  /// Wraps a screen so it renders only when the user may view [module].
  Widget guarded(String module, Widget Function() build) => ListenableBuilder(
        listenable: auth,
        builder: (_, _) => auth.canView(module) ? build() : const NoAccessView(),
      );

  return GoRouter(
    initialLocation: '/dashboard',
    refreshListenable: auth,
    redirect: (context, state) {
      final loc = state.uri.path;
      if (auth.status == AuthStatus.loading) return loc == '/splash' ? null : '/splash';
      if (auth.status == AuthStatus.signedOut) return loc == '/login' ? null : '/login';
      // Invited / password-reset users must choose a password before they can use the app.
      if (auth.needsPassword) return loc == '/set-password' ? null : '/set-password';
      if (loc == '/set-password' || loc == '/login' || loc == '/splash' || loc == '/') return '/dashboard';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const Scaffold(body: LoadingView())),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/set-password', builder: (_, _) => const SetPasswordScreen()),
      ShellRoute(
        builder: (_, _, child) => AppShell(child: child),
        routes: [
          GoRoute(path: '/dashboard', builder: (_, _) => guarded('dashboard', () => const DashboardScreen())),
          GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen()),
          GoRoute(path: '/clients', builder: (_, _) => guarded('clients', () => const ClientsScreen())),
          GoRoute(path: '/clients/:id', builder: (_, s) => guarded('clients', () => ClientDetailScreen(id: s.pathParameters['id']!))),
          GoRoute(path: '/projects', builder: (_, _) => guarded('projects', () => const ProjectsScreen())),
          GoRoute(path: '/videos', builder: (_, s) => guarded('videos', () => VideosScreen(key: ValueKey(s.uri.toString()), projectId: s.uri.queryParameters['project']))),
          GoRoute(path: '/videos/:id', builder: (_, s) => guarded('videos', () => VideoDetailScreen(id: s.pathParameters['id']!))),
          GoRoute(path: '/cameraman', builder: (_, _) => guarded('cameraman', () => const ShootsScreen())),
          GoRoute(path: '/editing', builder: (_, _) => guarded('editing', () => const EditingScreen())),
          GoRoute(path: '/delivery', builder: (_, _) => guarded('delivery', () => const DeliveryScreen())),
          GoRoute(path: '/coordinator', builder: (_, _) => guarded('coordinator', () => const CoordinatorScreen())),
          GoRoute(path: '/meta', builder: (_, _) => guarded('meta', () => const MetaScreen())),
          GoRoute(path: '/equipment', builder: (_, _) => guarded('equipment', () => const EquipmentScreen())),
          GoRoute(path: '/accounts', builder: (_, _) => guarded('accounts', () => const AccountsScreen())),
          GoRoute(path: '/payroll', builder: (_, _) => guarded('payroll', () => const PayrollScreen())),
          GoRoute(path: '/payslips', builder: (_, _) => guarded('payslips', () => const PayslipsScreen())),
          GoRoute(path: '/reports', builder: (_, _) => guarded('reports', () => const ReportsScreen())),
          GoRoute(path: '/notifications', builder: (_, _) => guarded('notifications', () => const NotificationsScreen())),
          GoRoute(path: '/attendance', builder: (_, _) => guarded('attendance', () => const AttendanceScreen())),
          GoRoute(path: '/leave', builder: (_, _) => guarded('leave', () => const LeaveScreen())),
          GoRoute(path: '/settings', builder: (_, _) => guarded('settings', () => const SettingsScreen())),
          GoRoute(path: '/employees', builder: (_, _) => guarded('employees', () => const EmployeesScreen())),
          GoRoute(path: '/employees/:id', builder: (_, s) => guarded('employees', () => EmployeeDetailScreen(id: s.pathParameters['id']!))),
          GoRoute(path: '/departments', builder: (_, _) => guarded('departments', () => const DepartmentsScreen())),
          GoRoute(path: '/access', builder: (_, _) => guarded('roles_permissions', () => const AccessScreen())),
          GoRoute(path: '/audit', builder: (_, _) => guarded('audit_logs', () => const AuditScreen())),
        ],
      ),
    ],
  );
}
