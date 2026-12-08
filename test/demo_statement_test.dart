import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:digital_ms/demo/demo_client.dart';

void main() {
  final client = DemoHttpClient();

  Future<Map<String, dynamic>> call(String m, String p, [Object? body]) async {
    final req = http.Request(m, Uri.parse('http://x/api/v1$p'))..headers['content-type'] = 'application/json';
    if (body != null) req.body = jsonEncode(body);
    final r = await http.Response.fromStream(await client.send(req));
    expect(r.statusCode, lessThan(300), reason: '$m $p -> ${r.body}');
    return r.body.isEmpty ? {} : (jsonDecode(r.body) as Object) is Map<String, dynamic> ? jsonDecode(r.body) as Map<String, dynamic> : {'list': jsonDecode(r.body)};
  }

  test('a UPI expense appears in that bank\'s statement and the balance after it matches the account', () async {
    final banks = ((await call('GET', '/accounts/bank-accounts'))['list'] as List).cast<Map<String, dynamic>>();
    final bank = banks.first;
    final before = await call('GET', '/accounts/bank-accounts/${bank['id']}/statement');
    expect(before['balance'], bank['current_balance']);

    await call('POST', '/accounts/transactions', {'direction': 'debit', 'amount': 1234, 'description': 'Statement test expense', 'method': 'upi', 'bank_account_id': bank['id']});
    final after = await call('GET', '/accounts/bank-accounts/${bank['id']}/statement');
    final items = (after['items'] as List).cast<Map<String, dynamic>>();
    expect((after['balance'] as num) + 1234, closeTo(before['balance'] as num, 0.001));
    expect(items.any((i) => i['description'] == 'Statement test expense' && i['direction'] == 'debit'), isTrue);
    // newest entry's running balance equals the account balance
    expect(items.first['balance_after'], after['balance']);
    // opening + in - out = balance
    expect((after['opening_balance'] as num) + (after['total_in'] as num) - (after['total_out'] as num), closeTo(after['balance'] as num, 0.001));
  });

  test('cash book shows the balance after each line, ending at cash in hand', () async {
    await call('POST', '/accounts/cash', {'kind': 'add', 'amount': 3000, 'note': 'Owner'});
    final cash = await call('GET', '/accounts/cash');
    final items = (cash['items'] as List).cast<Map<String, dynamic>>();
    expect(items.first['balance_after'], cash['balance']);
    expect(items.any((i) => i['description'] == 'Cash added: Owner' && i['direction'] == 'credit'), isTrue);
    expect(items.every((i) => i['balance_after'] is num), isTrue);
  });
}
