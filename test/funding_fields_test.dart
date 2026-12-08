import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:digital_ms/core/theme/app_theme.dart';
import 'package:digital_ms/features/accounts/funding_fields.dart';

void main() {
  final banks = [
    {'id': 'b1', 'bank_name': 'HDFC Bank', 'account_last4': '4321', 'current_balance': 120000},
    {'id': 'b2', 'bank_name': 'ICICI Bank', 'account_last4': '7788', 'current_balance': 45000},
  ];

  Widget host(FundingSources fs, FundingPick pick) => MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Form(child: Column(children: fundingFields(fs, pick, setState))),
          ),
        ),
      );

  test('request body: cash sends no bank, other methods send the chosen bank', () {
    final cash = FundingPick(method: 'cash')..bankId = 'b1';
    expect(cash.toBody(), {'method': 'cash'});
    final upi = FundingPick(method: 'upi')..bankId = 'b2';
    expect(upi.toBody(), {'method': 'upi', 'bank_account_id': 'b2'});
  });

  test('a single bank is preselected', () {
    expect(FundingPick(sources: FundingSources(0, [banks.first])).bankId, 'b1');
    expect(FundingPick(sources: FundingSources(0, banks)).bankId, isNull);
  });

  testWidgets('UPI/bank shows the bank list with balances; cash hides it and shows cash in hand', (tester) async {
    final pick = FundingPick(method: 'upi');
    await tester.pumpWidget(host(FundingSources(3000, banks), pick));
    expect(find.text('Bank account *'), findsOneWidget);
    expect(find.textContaining('Cash in hand'), findsNothing);

    // switch to cash
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash').last);
    await tester.pumpAndSettle();
    expect(find.text('Bank account *'), findsNothing);
    expect(find.textContaining('Cash in hand: ₹3,000.00'), findsOneWidget);
    expect(pick.isCash, isTrue);
    expect(pick.bankId, isNull);

    // and back to GPay: bank picker returns
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('GPay').last);
    await tester.pumpAndSettle();
    expect(find.text('Bank account *'), findsOneWidget);
  });

  testWidgets('with no active bank, non-cash methods explain what to do', (tester) async {
    await tester.pumpWidget(host(FundingSources(0, const []), FundingPick(method: 'gpay')));
    expect(find.textContaining('No active bank account'), findsOneWidget);
  });
}
