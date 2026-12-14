import 'dart:convert';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

/// Current GPS position, or null if the user said no / location is off.
Future<Position?> currentPosition() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
    return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium));
  } catch (_) {
    return null;
  }
}

/// One-off reverse geocoding via OpenStreetMap Nominatim (free, rate limited:
/// call only on an explicit user action, never in a loop). Returns a short
/// area name such as "Gulberg", or null.
Future<String?> reverseGeocode(double lat, double lng) async {
  try {
    final uri = Uri.parse('https://nominatim.openstreetmap.org/reverse'
        '?format=jsonv2&zoom=16&lat=$lat&lon=$lng');
    final r = await http
        .get(uri, headers: {'User-Agent': 'Linkora/1.0 (student project)', 'Accept-Language': 'en'})
        .timeout(const Duration(seconds: 6));
    if (r.statusCode != 200) return null;
    final a = (jsonDecode(r.body) as Map<String, dynamic>)['address'] as Map<String, dynamic>?;
    if (a == null) return null;
    for (final k in ['suburb', 'neighbourhood', 'quarter', 'road', 'village', 'town', 'city_district']) {
      if (a[k] != null) return a[k].toString();
    }
    return null;
  } catch (_) {
    return null;
  }
}
