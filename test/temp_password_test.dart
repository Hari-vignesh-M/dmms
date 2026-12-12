import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:digital_ms/demo/demo_client.dart';
import 'package:digital_ms/features/employees/reset_password_dialog.dart';

void main() {
  group('temporary passwords', () {
    test('generated passwords are long enough, readable and different each time', () {
      final a = generateTempPassword();
      expect(a.length, 12);
      expect(RegExp(r'^[A-HJ-NP-Za-km-z2-9]+$').hasMatch(a), isTrue, reason: 'no look-alike characters: $a');
      expect(generateTempPassword(), isNot(a));
      expect(tempPasswordError(a), isNull);
    });

    test('validation: required in the reset dialog, optional when creating', () {
      expect(tempPasswordError(''), 'Enter a password');
      expect(tempPasswordError('', optional: true), isNull);
      expect(tempPasswordError('short'), 'Use at least 8 characters');
      expect(tempPasswordError('short', optional: true), 'Use at least 8 characters');
      expect(tempPasswordError('long-enough'), isNull);
    });
  });

  group('demo reset-password route', () {
    final client = DemoHttpClient();
    Future<http.Response> send(String method, String path, [Object? body]) async {
      final req = http.Request(method, Uri.parse('http://x/api/v1$path'))
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode(body ?? {});
      return http.Response.fromStream(await client.send(req));
    }

    Future<String> firstEmployeeId() async {
      final res = await send('GET', '/employees');
      return (jsonDecode(res.body)['items'] as List).first['id'] as String;
    }

    test('accepts a valid password', () async {
      final res = await send('POST', '/employees/${await firstEmployeeId()}/reset-password', {'password': 'Temp-pass-123'});
      expect(res.statusCode, inInclusiveRange(200, 299), reason: res.body); // the demo client answers every POST with 201
      expect(jsonDecode(res.body)['ok'], isTrue);
    });

    test('rejects a short password', () async {
      final res = await send('POST', '/employees/${await firstEmployeeId()}/reset-password', {'password': 'abc'});
      expect(res.statusCode, 400, reason: res.body);
    });
  });
}
