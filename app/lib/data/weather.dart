import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../models.dart';

/// Počasie k úlovku z Open-Meteo (zadarmo, bez kľúča).
///
/// Poloha sa zistí len približne (do ~1 km), použije sa iba na dopyt
/// o počasie a nikam sa neukladá.
class WeatherService {
  const WeatherService();

  Future<Weather?> current() async {
    try {
      final pos = await _position();
      if (pos == null) return null;
      return await fetch(pos.latitude, pos.longitude, DateTime.now());
    } on Exception catch (e) {
      debugPrint('počasie: $e');
      return null;
    }
  }

  Future<Position?> _position() async {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return null;
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.low,
        timeLimit: Duration(seconds: 15),
      ),
    );
  }

  /// Zaokrúhlenie na 2 desatinné miesta (~1 km) aj pri dopyte.
  static Uri url(double lat, double lon) =>
      Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': lat.toStringAsFixed(2),
        'longitude': lon.toStringAsFixed(2),
        'current':
            'temperature_2m,pressure_msl,wind_speed_10m,'
            'wind_direction_10m,cloud_cover',
        'hourly': 'pressure_msl',
        'past_hours': '3',
        'forecast_hours': '1',
        'timezone': 'UTC',
      });

  Future<Weather?> fetch(double lat, double lon, DateTime at) async {
    final res = await http
        .get(url(lat, lon))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    return parse(jsonDecode(res.body) as Map<String, dynamic>, at);
  }

  static Weather? parse(Map<String, dynamic> j, DateTime at) {
    final cur = j['current'] as Map<String, dynamic>?;
    if (cur == null) return null;
    double? d(String k) => (cur[k] as num?)?.toDouble();
    final pressure = d('pressure_msl');
    final temp = d('temperature_2m');
    if (pressure == null || temp == null) return null;
    final hourly = (j['hourly']?['pressure_msl'] as List?)
        ?.whereType<num>()
        .toList();
    final trend = hourly == null || hourly.isEmpty
        ? null
        : double.parse((pressure - hourly.first).toStringAsFixed(1));
    return Weather(
      tempC: temp,
      pressureHpa: pressure,
      pressureTrend: trend,
      windKmh: d('wind_speed_10m'),
      windDirDeg: d('wind_direction_10m'),
      cloudPct: d('cloud_cover'),
      moonPhase: moonPhaseOf(at),
    );
  }
}
