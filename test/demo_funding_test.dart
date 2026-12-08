import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:digital_ms/demo/demo_client.dart';

void main() {
  final client = DemoHttpClient();

  Future<http.Response> call(String method, String path, [Map<String, dynamic>? body]) async {
    final req = http.Request(method, Uri.parse('http://x/api/v1$path'));
    if (body != null) {
      req.headers['content-type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    return http.Response.fromStream(await client.send(req));
  }

  Future<Map> getJson(String path) async {
    final r = await call('GET', path);
    expect(r.statusCode, 200, reason: '$path -> ${r.body}');
    return jsonDecode(r.body) as Map;
  }

  Future<num> cash() async => (await getJson('/accounts/cash'))['balance'] as num;

  Future<num> bank(String id) async {
    final fs = await getJson('/accounts/funding-sources');
    return ((fs['banks'] as List).firstWhere((b) => b['id'] == id))['current_balance'] as num;
  }

  Future<String> openInvoiceId() async {
    final inv = await getJson('/accounts/invoices?status=pending&pageSize=50');
    return (inv['items'] as List).first['id'] as String;
  }

  String err(http.Response r) => (jsonDecode(r.body) as Map)['error'] as String;

  test('UPI payment without a bank is rejected', () async {
    final id = await openInvoiceId();
    final r = await call('POST', '/accounts/invoices/$id/payments', {'amount': 100, 'method': 'upi'});
    expect(r.statusCode, 400);
    expect(err(r), 'Choose the bank account for this payment');
  });

  test('UPI payment with a bank raises that bank balance', () async {
    final id = await openInvoiceId();
    final before = await bank('bank-2');
    final r = await call('POST', '/accounts/invoices/$id/payments', {'amount': 500, 'method': 'upi', 'bank_account_id': 'bank-2'});
    expect(r.statusCode, 201, reason: r.body);
    expect(await bank('bank-2'), before + 500);
  });

  test('cash expense above cash balance is rejected', () async {
    final bal = await cash();
    final r = await call('POST', '/accounts/transactions', {'direction': 'debit', 'amount': bal + 1000, 'description': 'Too much cash', 'method': 'cash'});
    expect(r.statusCode, 400);
    expect(err(r), startsWith('Not enough cash in hand (₹'));
  });

  test('owner cash, cash income and cash expense move the cash balance', () async {
    final b0 = await cash();
    var r = await call('POST', '/accounts/cash', {'kind': 'add', 'amount': 3000, 'note': 'Owner top-up'});
    expect(r.statusCode, 201, reason: r.body);
    expect(await cash(), b0 + 3000);

    r = await call('POST', '/accounts/transactions', {'direction': 'credit', 'amount': 700, 'description': 'Cash income', 'method': 'cash'});
    expect(r.statusCode, 201, reason: r.body);
    expect(await cash(), b0 + 3700);

    r = await call('POST', '/accounts/transactions', {'direction': 'debit', 'amount': 1200, 'description': 'Cash expense', 'method': 'cash', 'bank_account_id': 'bank-1'});
    expect(r.statusCode, 201, reason: r.body);
    expect((jsonDecode(r.body) as Map)['bank_account_id'], isNull);
    expect(await cash(), b0 + 2500);

    final c = await getJson('/accounts/cash');
    expect((c['items'] as List).first['id'], isNotNull);
    expect(c['balance'], c['total_in'] - c['total_out']);
    final s = await getJson('/accounts/summary');
    expect(s['cash_balance'], c['balance']);
  });

  test('bank expense lowers that bank balance and needs enough balance', () async {
    final before = await bank('bank-1');
    final r = await call('POST', '/accounts/transactions', {'direction': 'debit', 'amount': 1500, 'description': 'Bank expense', 'method': 'bank_transfer', 'bank_account_id': 'bank-1'});
    expect(r.statusCode, 201, reason: r.body);
    expect(await bank('bank-1'), before - 1500);

    final big = await call('POST', '/accounts/transactions', {'direction': 'debit', 'amount': before * 10, 'description': 'Huge expense', 'method': 'bank_transfer', 'bank_account_id': 'bank-1'});
    expect(big.statusCode, 400);
    expect(err(big), startsWith('Not enough balance in HDFC Bank (₹'));
  });
}
