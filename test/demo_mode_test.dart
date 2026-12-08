import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:digital_ms/demo/demo_client.dart';

void main() {
  final client = DemoHttpClient();
  final month = DateTime.now().toIso8601String().substring(0, 7);

  Future<http.Response> get(String path) async {
    final res = await client.send(http.Request('GET', Uri.parse('http://x/api/v1$path')));
    return http.Response.fromStream(res);
  }

  test('every screen endpoint answers 200 with the shape the UI reads', () async {
    final lists = [
      '/clients', '/employees', '/projects', '/videos', '/shoots', '/delivery', '/equipment', '/accounts/invoices',
      '/accounts/transactions?month=$month', '/attendance', '/payroll/deductions?month=$month', '/audit-logs', '/notifications',
      '/org/departments', '/org/designations', '/meta/campaigns', '/meta/posts', '/coordinator/follow-ups', '/coordinator/feedback',
      '/leave/leaves', '/leave/permissions', '/payroll?month=$month',
    ];
    for (final p in lists) {
      final r = await get(p);
      expect(r.statusCode, 200, reason: '$p -> ${r.body}');
      final j = jsonDecode(r.body) as Map;
      expect(j['items'], isA<List>(), reason: p);
      expect(j['total'], isA<int>(), reason: p);
    }
    for (final p in [
      '/auth/me', '/dashboard/summary', '/settings', '/access/roles', '/access/modules', '/equipment/summary', '/equipment/mine',
      '/accounts/summary', '/accounts/bank-accounts', '/attendance/today', '/attendance/report?month=$month', '/delivery/summary',
      '/editing/workload', '/meta/summary', '/coordinator/clients', '/notifications/unread-count', '/reports', '/payroll/mine',
      '/payroll/preview?month=$month', '/leave/permissions/usage', '/reports/clients', '/reports/income', '/reports/payroll',
    ]) {
      final r = await get(p);
      expect(r.statusCode, 200, reason: '$p -> ${r.body}');
    }
  });

  test('creating a client makes it appear in the list', () async {
    final before = jsonDecode((await get('/clients')).body)['total'] as int;
    final req = http.Request('POST', Uri.parse('http://x/api/v1/clients'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'business_name': 'Demo Test Co', 'contact_person': 'Asha', 'phone': '9876543210', 'monthly_package_amount': 10000, 'status': 'active'});
    final res = await http.Response.fromStream(await client.send(req));
    expect(res.statusCode, 201, reason: res.body);
    final after = jsonDecode((await get('/clients')).body)['total'] as int;
    expect(after, before + 1);
  });
}
