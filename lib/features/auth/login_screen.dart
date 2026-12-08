import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/basics.dart';
import '../../core/config/app_config.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await context.read<AuthProvider>().signIn(_email.text, _password.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  Future<void> _forgot() async {
    if (_email.text.trim().isEmpty || !_email.text.contains('@')) {
      setState(() => _error = 'Enter your email above, then tap "Forgot password".');
      return;
    }
    final err = await context.read<AuthProvider>().sendPasswordReset(_email.text);
    if (!mounted) return;
    showMessage(context, err ?? 'Password reset link sent. Check your inbox.', error: err != null);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final formCard = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Welcome back', style: t.headlineMedium?.copyWith(color: AppColors.primaryDark)),
            const SizedBox(height: 6),
            Text('Sign in with your work account.', style: t.bodyMedium?.copyWith(color: AppColors.textSecondary)),
            if (AppConfig.demoMode) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(8)),
                child: Text('Demo mode: sample data, nothing is saved. Enter any email and password.', style: t.bodySmall),
              ),
            ],
            const SizedBox(height: 28),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline)),
              validator: (v) => (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _password,
              obscureText: _obscure,
              autofillHints: const [AutofillHints.password],
              onFieldSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined), onPressed: () => setState(() => _obscure = !_obscure)),
              ),
              validator: (v) => (v == null || v.isEmpty) ? 'Enter your password' : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              Text(_error!, style: t.bodyMedium?.copyWith(color: AppColors.danger)),
            ],
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Sign in'),
              ),
            ),
            const SizedBox(height: 8),
            Align(alignment: Alignment.center, child: TextButton(onPressed: _forgot, child: const Text('Forgot password?'))),
          ]),
        ),
      ),
    );

    return Scaffold(
      backgroundColor: AppColors.backgroundAlt,
      body: Row(children: [
        if (wide)
          Expanded(
            child: Container(
              color: AppColors.primaryDark,
              padding: const EdgeInsets.all(56),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(14)),
                  alignment: Alignment.center,
                  child: Text('D', style: t.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(height: 28),
                Text('Digital Marketing\nManagement System', style: t.displaySmall?.copyWith(color: Colors.white)),
                const SizedBox(height: 16),
                Text('Clients, production, teams, attendance and accounts — one workspace for the whole agency.', style: t.bodyLarge?.copyWith(color: Colors.white70, height: 1.6)),
              ]),
            ),
          ),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              child: wide
                  ? formCard
                  : Card(margin: const EdgeInsets.all(16), child: formCard),
            ),
          ),
        ),
      ]),
    );
  }
}
