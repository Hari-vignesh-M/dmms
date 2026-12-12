import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:digital_ms/core/utils/punch_location.dart';
import 'package:digital_ms/demo/demo_client.dart';

void main() {
  group('PunchLocation helpers', () {
    test('json carries position and rounded accuracy; accuracy is omitted when unknown', () {
      expect(const PunchLocation(lat: 12.9716, lng: 77.5946, accuracyM: 18.456).toJson(), {'lat': 12.9716, 'lng': 77.5946, 'accuracy_m': 18.5});
      expect(const PunchLocation(lat: 1, lng: 2).toJson(), {'lat': 1, 'lng': 2});
    });

    test('map link and coordinate text', () {
      expect(mapsUri(12.9716, 77.5946).toString(), 'https://www.google.com/maps?q=12.9716%2C77.5946');
      expect(coordinatesText(12.9716, 77.5946, 18.4), '12.97160, 77.59460 (±18 m)');
      expect(coordinatesText(12.9716, 77.5946), '12.97160, 77.59460');
    });

    test('the reader can be replaced, and failures carry a readable message', () async {
      final original = punchLocationReader;
      addTearDown(() => punchLocationReader = original);
      punchLocationReader = () async => const PunchLocation(lat: 9.9, lng: 78.1);
      expect((await currentPunchLocation()).lat, 9.9);
      punchLocationReader = () async => throw const LocationException('Location is turned off');
      await expectLater(currentPunchLocation(), throwsA(isA<LocationException>().having((e) => e.toString(), 'message', 'Location is turned off')));
    });
  });

  group('demo check-in / check-out', () {
    final client = DemoHttpClient();
    Future<http.Response> post(String path, Object body) async {
      final req = http.Request('POST', Uri.parse('http://x/api/v1$path'))
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode(body);
      return http.Response.fromStream(await client.send(req));
    }

    test('a punch without a valid position is refused', () async {
      expect((await post('/attendance/check-in', {})).statusCode, 400);
      expect((await post('/attendance/check-in', {'lat': 95, 'lng': 10})).statusCode, 400);
      expect((await post('/attendance/check-in', {'lat': 10, 'lng': 200})).statusCode, 400);
    });

    test('check-in then check-out store where each happened', () async {
      final inRes = await post('/attendance/check-in', {'lat': 12.9716, 'lng': 77.5946, 'accuracy_m': 18.5});
      expect(inRes.statusCode, anyOf(201, 409), reason: inRes.body); // 409 if the demo seed already has today
      if (inRes.statusCode == 201) {
        final row = jsonDecode(inRes.body) as Map;
        expect(row['check_in_lat'], 12.9716);
        expect(row['check_in_lng'], 77.5946);
        expect(row['check_in_accuracy_m'], 18.5);
      }
      final outRes = await post('/attendance/check-out', {'lat': 12.9720, 'lng': 77.5950});
      if (outRes.statusCode == 201) {
        final row = jsonDecode(outRes.body) as Map;
        expect(row['check_out_lat'], 12.972);
        expect(row['check_out_lng'], 77.595);
      }
    });
  });
}
