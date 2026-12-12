import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../network/api_client.dart';
import '../config/app_config.dart';
import '../network/api_exception.dart';

enum AuthStatus { loading, signedOut, signedIn }

/// Session + effective permissions. Permissions come from the server (`/auth/me`);
/// the UI uses them only to hide things — the API enforces them again.
class AuthProvider extends ChangeNotifier {
  /// `recovery` or `invite` when this page load came from an emailed link, else null. Set in main().
  static String? emailLinkType;

  /// Reads the `type=` of a Supabase email link (`#access_token=…&type=recovery`).
  static String? linkTypeOf(Uri uri) {
    final text = '${uri.fragment}&${uri.query}';
    final m = RegExp(r'(?:^|[&?#])type=(recovery|invite)(?:&|$)').firstMatch(text);
    return m?.group(1);
  }

  AuthProvider(this._api) {
    if (AppConfig.demoMode) {
      status = AuthStatus.signedOut;
      return;
    }
    _sub = Supabase.instance.client.auth.onAuthStateChange.listen((s) {
      if (s.event == AuthChangeEvent.passwordRecovery) {
        // Opened from a "reset password" email: the link signs them in, they must now choose a password.
        needsPassword = true;
        notifyListeners();
      }
      if (s.event == AuthChangeEvent.signedOut) {
        _reset();
      } else if (s.session != null && status == AuthStatus.signedOut) {
        loadProfile();
      }
    });
    if (Supabase.instance.client.auth.currentSession != null) {
      if (emailLinkType != null) needsPassword = true; // arrived by invite / reset link: choose a password first
      loadProfile();
    } else {
      status = AuthStatus.signedOut;
    }
  }

  /// Test seam: build a provider with fixed permissions, no Supabase.
  AuthProvider.fake({required this.superAdmin, Set<String> perms = const {}, this.employee})
      : _api = ApiClient(),
        // ignore: prefer_initializing_formals
        _perms = perms,
        status = AuthStatus.signedIn;

  final ApiClient _api;
  StreamSubscription<AuthState>? _sub;

  AuthStatus status = AuthStatus.loading;
  Map<String, dynamic>? employee;
  bool superAdmin = false;
  Set<String> _perms = {};
  String? error;

  /// True when the person arrived through an invite or reset-password link and has not chosen a
  /// password yet. The router then keeps them on the "Set password" screen.
  bool needsPassword = false;

  String get name => employee?['full_name'] as String? ?? '';
  String get email => employee?['email'] as String? ?? '';
  String get roleName => (employee?['role'] as Map?)?['name'] as String? ?? '';
  String? get employeeId => employee?['id'] as String?;

  bool can(String module, String action) => superAdmin || _perms.contains('$module:$action');
  bool canView(String module) => can(module, 'view');

  Future<void> loadProfile() async {
    try {
      final me = await _api.get('/auth/me') as Map<String, dynamic>;
      employee = me['employee'] as Map<String, dynamic>;
      superAdmin = me['superAdmin'] == true;
      _perms = {for (final p in (me['permissions'] as List)) p as String};
      error = null;
      // Invited employees get a session from the email link but no password. Until they set one
      // (which stamps password_set in their profile) they could never sign in again.
      final user = Supabase.instance.client.auth.currentUser;
      if (user != null && user.invitedAt != null && user.userMetadata?['password_set'] != true) needsPassword = true;
      // An admin created the login (or reset the password) with a temporary password: change it first.
      if (user != null && user.userMetadata?['must_change_password'] == true) needsPassword = true;
      status = AuthStatus.signedIn;
    } on ApiException catch (e) {
      error = e.message;
      if (!AppConfig.demoMode) await Supabase.instance.client.auth.signOut();
      status = AuthStatus.signedOut;
    }
    notifyListeners();
  }

  /// Returns an error message, or null on success.
  Future<String?> signIn(String email, String password) async {
    try {
      if (AppConfig.demoMode) {
        if (email.trim().isEmpty || password.isEmpty) return "Enter any email and password for the demo.";
      } else {
        await Supabase.instance.client.auth.signInWithPassword(email: email.trim(), password: password);
      }
      await loadProfile();
      return status == AuthStatus.signedIn ? null : (error ?? 'Sign-in failed');
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return 'Sign-in failed. Please try again.';
    }
  }

  Future<String?> sendPasswordReset(String email) async {
    try {
      if (AppConfig.demoMode) return 'Password reset is not available in demo mode.';
      await Supabase.instance.client.auth.resetPasswordForEmail(email.trim());
      return null;
    } on AuthException catch (e) {
      return e.message;
    }
  }

  /// Saves the password chosen on the "Set password" screen. Returns an error message, or null on success.
  Future<String?> setPassword(String password) async {
    try {
      await Supabase.instance.client.auth.updateUser(UserAttributes(password: password, data: {'password_set': true, 'must_change_password': false}));
      needsPassword = false;
      notifyListeners();
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return 'Could not save the password. Please try again.';
    }
  }

  Future<void> signOut() async {
    if (!AppConfig.demoMode) await Supabase.instance.client.auth.signOut();
    _reset();
  }

  void _reset() {
    employee = null;
    superAdmin = false;
    _perms = {};
    needsPassword = false;
    status = AuthStatus.signedOut;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
