import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app/router.dart';
import 'core/auth/auth_provider.dart';
import 'core/config/app_config.dart';
import 'core/network/api_client.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!AppConfig.isConfigured) {
    runApp(const _MissingConfigApp());
    return;
  }
  // Invite and reset-password emails open the site with the sign-in token in the address. Supabase
  // consumes it during initialize(), and the "password recovery" event it fires is gone before the
  // app can listen, so remember what kind of link this was up front.
  AuthProvider.emailLinkType = AuthProvider.linkTypeOf(Uri.base);
  // Implicit flow: the email link works on any device/browser, not only the one that asked for the reset.
  if (!AppConfig.demoMode) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      // ignore: deprecated_member_use
      anonKey: AppConfig.supabaseAnonKey,
      authOptions: const FlutterAuthClientOptions(authFlowType: AuthFlowType.implicit),
    );
  }
  runApp(const DmmsApp());
}

class DmmsApp extends StatefulWidget {
  const DmmsApp({super.key});

  @override
  State<DmmsApp> createState() => _DmmsAppState();
}

class _DmmsAppState extends State<DmmsApp> {
  final _api = ApiClient();
  late final AuthProvider _auth = AuthProvider(_api);
  late final _router = buildRouter(_auth);

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: _api),
        ChangeNotifierProvider<AuthProvider>.value(value: _auth),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: Consumer<ThemeProvider>(
        builder: (_, theme, _) => MaterialApp.router(
          title: 'DMMS',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: theme.mode,
          routerConfig: _router,
        ),
      ),
    );
  }
}

class _MissingConfigApp extends StatelessWidget {
  const _MissingConfigApp();

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: const Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: SelectableText(
                'DMMS is not configured.\n\nRun with:\nflutter run -d chrome --dart-define=SUPABASE_URL=https://xxxx.supabase.co --dart-define=SUPABASE_ANON_KEY=... --dart-define=API_BASE_URL=http://localhost:4000/api/v1',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}
