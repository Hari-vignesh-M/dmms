/// Build-time configuration. Pass with:
/// flutter run -d chrome --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=... --dart-define=API_BASE_URL=http://localhost:4000/api/v1
/// The anon key is public by design; NEVER put the service-role key here.
///
/// Preview without any backend:  flutter run -d chrome --dart-define=DEMO_MODE=true
class AppConfig {
  AppConfig._();
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://localhost:4000/api/v1');

  /// Fake in-memory API + sign-in, no Supabase and no Node backend. For previews only.
  static const demoMode = bool.fromEnvironment('DEMO_MODE');

  static bool get isConfigured => demoMode || (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty);
}
