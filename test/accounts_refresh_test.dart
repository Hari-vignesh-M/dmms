import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:digital_ms/core/auth/auth_provider.dart';
import 'package:digital_ms/core/network/api_client.dart';
import 'package:digital_ms/core/theme/app_theme.dart';
import 'package:digital_ms/demo/demo_client.dart';
import 'package:digital_ms/features/accounts/accounts_screen.dart';

void main() {
  testWidgets('Bank accounts and Cash in hand show fresh balances after an entry is saved elsewhere', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final demo = DemoHttpClient();
    final api = ApiClient(client: demo);

    Future<dynamic> call(String m, String p, [Object? body]) async {
      final req = http.Request(m, Uri.parse('http://x/api/v1$p'))..headers['content-type'] = 'application/json';
      if (body != null) req.body = jsonEncode(body);
      final r = await http.Response.fromStream(await demo.send(req));
      expect(r.statusCode, lessThan(300), reason: '$m $p -> ${r.body}');
      return jsonDecode(r.body);
    }

    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider<AuthProvider>.value(value: AuthProvider.fake(superAdmin: true)),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const Scaffold(body: AccountsScreen())),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // Open the Bank accounts tab and remember the first bank's balance.
    await tester.tap(find.text('Bank accounts'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final banks = (await tester.runAsync(() => call('GET', '/accounts/bank-accounts')) as List).cast<Map<String, dynamic>>();
    final bank = banks.first;
    final before = bank['current_balance'] as num;

    // Cash too.
    await tester.tap(find.text('Cash in hand'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final cashBefore = ((await tester.runAsync(() => call('GET', '/accounts/cash')))! as Map)['balance'] as num;

    // Save a UPI expense (bank) and a cash income through the API, as the entry form would.
    await tester.runAsync(() => call('POST', '/accounts/transactions', {'direction': 'debit', 'amount': 1000, 'description': 'Refresh test UPI', 'method': 'upi', 'bank_account_id': bank['id']}));
    await tester.runAsync(() => call('POST', '/accounts/transactions', {'direction': 'credit', 'amount': 700, 'description': 'Refresh test cash in', 'method': 'cash'}));

    // Come back to the Bank accounts tab: it must reload and show the new balance.
    await tester.tap(find.text('Bank accounts'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    String inr(num v) {
      final s = v.toStringAsFixed(2);
      final parts = s.split('.');
      var whole = parts[0];
      if (whole.length > 3) {
        final last3 = whole.substring(whole.length - 3);
        var rest = whole.substring(0, whole.length - 3);
        final groups = <String>[];
        while (rest.length > 2) {
          groups.insert(0, rest.substring(rest.length - 2));
          rest = rest.substring(0, rest.length - 2);
        }
        if (rest.isNotEmpty) groups.insert(0, rest);
        whole = '${groups.join(',')},$last3';
      }
      return '₹$whole.${parts[1]}';
    }

    expect(find.text(inr(before - 1000)), findsOneWidget, reason: 'bank card should show the new balance');

    // And the Cash in hand tab.
    await tester.tap(find.text('Cash in hand'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text(inr(cashBefore + 700)), findsWidgets, reason: 'cash in hand should show the new balance');
  });
}
