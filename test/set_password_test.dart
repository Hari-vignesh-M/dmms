import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:digital_ms/core/auth/auth_provider.dart';
import 'package:digital_ms/core/theme/app_theme.dart';
import 'package:digital_ms/features/auth/set_password_screen.dart';

Widget _app() => ChangeNotifierProvider<AuthProvider>.value(
      value: AuthProvider.fake(superAdmin: false),
      child: MaterialApp(theme: AppTheme.light, home: const SetPasswordScreen()),
    );

void main() {
  testWidgets('rejects a short password', (tester) async {
    await tester.pumpWidget(_app());
    await tester.enterText(find.widgetWithText(TextFormField, 'New password'), 'short');
    await tester.enterText(find.widgetWithText(TextFormField, 'Confirm password'), 'short');
    await tester.tap(find.text('Save password'));
    await tester.pump();
    expect(find.text('Use at least 8 characters'), findsOneWidget);
  });

  testWidgets('rejects mismatched passwords', (tester) async {
    await tester.pumpWidget(_app());
    await tester.enterText(find.widgetWithText(TextFormField, 'New password'), 'long-enough-1');
    await tester.enterText(find.widgetWithText(TextFormField, 'Confirm password'), 'long-enough-2');
    await tester.tap(find.text('Save password'));
    await tester.pump();
    expect(find.text('Passwords do not match'), findsOneWidget);
  });

  test('recognises invite and reset links, ignores everything else', () {
    expect(AuthProvider.linkTypeOf(Uri.parse('https://x.app/#access_token=abc&expires_in=3600&refresh_token=r&token_type=bearer&type=recovery')), 'recovery');
    expect(AuthProvider.linkTypeOf(Uri.parse('https://x.app/#access_token=abc&type=invite')), 'invite');
    expect(AuthProvider.linkTypeOf(Uri.parse('https://x.app/#/login')), isNull);
    expect(AuthProvider.linkTypeOf(Uri.parse('https://x.app/#/clients?type=recovery_notes')), isNull);
    expect(AuthProvider.linkTypeOf(Uri.parse('https://x.app/')), isNull);
  });

  test('a fresh provider does not ask for a password', () {
    expect(AuthProvider.fake(superAdmin: true).needsPassword, isFalse);
  });
}
