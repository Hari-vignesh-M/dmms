import 'dart:async';
import 'package:geolocator/geolocator.dart';

/// Where the person was when they punched in or out.
class PunchLocation {
  const PunchLocation({required this.lat, required this.lng, this.accuracyM});
  final double lat;
  final double lng;

  /// Estimated radius of error in metres (null when the device does not say).
  final double? accuracyM;

  Map<String, dynamic> toJson() => {'lat': lat, 'lng': lng, if (accuracyM != null) 'accuracy_m': double.parse(accuracyM!.toStringAsFixed(1))};
}

/// Shown to the user as-is, so each message says what to do about it.
class LocationException implements Exception {
  const LocationException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Reads the current position. Replaced in tests so no GPS is needed.
Future<PunchLocation> Function() punchLocationReader = _readDeviceLocation;

Future<PunchLocation> currentPunchLocation() => punchLocationReader();

Future<PunchLocation> _readDeviceLocation() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const LocationException('Location is turned off on this device. Turn it on and try again.');
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
  if (permission == LocationPermission.denied) {
    throw const LocationException('Location permission is needed to check in or out. Allow it when asked, then try again.');
  }
  if (permission == LocationPermission.deniedForever) {
    throw const LocationException('Location is blocked for this site. Allow it in your browser or phone settings (the lock icon beside the address), then try again.');
  }
  try {
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
    );
    return PunchLocation(lat: p.latitude, lng: p.longitude, accuracyM: p.accuracy);
  } on TimeoutException {
    throw const LocationException('Could not get your location in time. Check that location is on and you have a signal, then try again.');
  } catch (_) {
    throw const LocationException('Could not read your location. Check that location is on, then try again.');
  }
}

/// A link that opens the position in Google Maps.
Uri mapsUri(num lat, num lng) => Uri.https('www.google.com', '/maps', {'q': '$lat,$lng'});

/// "12.97160, 77.59460 (±18 m)" – for places a map link will not fit.
String coordinatesText(num lat, num lng, [num? accuracyM]) =>
    '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}${accuracyM == null ? '' : ' (±${accuracyM.round()} m)'}';
