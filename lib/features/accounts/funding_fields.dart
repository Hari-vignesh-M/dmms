import 'package:flutter/material.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';

/// How money was paid or received. Cash needs no bank; every other method must name the bank account.
const paymentMethods = ['cash', 'bank_transfer', 'upi', 'gpay', 'other'];

String methodLabel(String m) => switch (m) {
      'cash' => 'Cash',
      'bank_transfer' => 'Bank transfer',
      'upi' => 'UPI',
      'gpay' => 'GPay',
      _ => 'Other',
    };

/// Live balances of the places money can sit: cash in hand and the active bank accounts.
class FundingSources {
  FundingSources(this.cash, this.banks);
  final num cash;
  final List<Map<String, dynamic>> banks;

  static Future<FundingSources> load(ApiClient api) async {
    final d = await api.get('/accounts/funding-sources') as Map<String, dynamic>;
    return FundingSources(d['cash_balance'] as num, (d['banks'] as List).cast<Map<String, dynamic>>());
  }
}

/// The user's choice in a payment form.
class FundingPick {
  FundingPick({this.method = 'bank_transfer', FundingSources? sources}) {
    if (sources != null && sources.banks.length == 1) bankId = sources.banks.first['id'] as String;
  }
  String method;
  String? bankId;

  bool get isCash => method == 'cash';

  /// Fields to merge into the request body. Cash sends no bank.
  Map<String, dynamic> toBody() => {'method': method, if (!isCash) 'bank_account_id': bankId};
}

/// Method dropdown, then either the cash balance (cash) or a bank dropdown with balances (everything else).
List<Widget> fundingFields(FundingSources fs, FundingPick pick, void Function(VoidCallback) setS, {String methodLabelText = 'Paid by'}) {
  final banks = fs.banks;
  return [
    DropdownButtonFormField<String>(
      initialValue: pick.method,
      decoration: InputDecoration(labelText: methodLabelText),
      items: [for (final m in paymentMethods) DropdownMenuItem(value: m, child: Text(methodLabel(m)))],
      onChanged: (v) => setS(() {
        pick.method = v ?? pick.method;
        if (pick.isCash) pick.bankId = null;
      }),
    ),
    if (pick.isCash)
      _Note(icon: Icons.payments_outlined, text: 'Cash in hand: ${money(fs.cash, decimals: true)}')
    else if (banks.isEmpty)
      const _Note(icon: Icons.info_outline, text: 'No active bank account. Add one under Accounts → Bank accounts, or choose Cash.', warn: true)
    else
      DropdownButtonFormField<String>(
        initialValue: pick.bankId,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Bank account *'),
        items: [
          for (final b in banks)
            DropdownMenuItem(
              value: b['id'] as String,
              child: Text('${b['bank_name']}${b['account_last4'] == null ? '' : ' •••• ${b['account_last4']}'} · ${money(b['current_balance'] as num, decimals: true)}', overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setS(() => pick.bankId = v),
        validator: (v) => v == null ? 'Choose the bank account' : null,
      ),
  ];
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text, this.warn = false});
  final IconData icon;
  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final color = warn ? AppColors.warning : Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, size: 18, color: color),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color))),
    ]);
  }
}
