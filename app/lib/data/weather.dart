import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../models.dart';

/// Približné miesto úlovku (2 desatinné miesta, ~1 km). Len v telefóne.
class Place {
  const Place(this.lat, this.lon);
  factory Place.coarse(double lat, double lon) => Place(
    double.parse(lat.toStringAsFixed(2)),
    double.parse(lon.toStringAsFixed(2)),
  );
  final double lat;
  final double lon;
}

/// Počasie k úlovku z Open-Meteo (zadarmo, bez kľúča).
///
/// Poloha sa zistí len približne (do ~1 km), použije sa iba na dopyt
/// o počasie a nikam sa neukladá.
class WeatherService {
  const WeatherService();

  Future<Weather?> current() async => (await currentWithPlace()).weather;

  /// Počasie aj približné miesto (~1 km). Miesto sa hodí, keď nie je
  /// signál: GPS funguje aj bez neho a počasie sa doplní neskôr.
  /// Miesto ostáva len v telefóne, na server sa neposiela.
  Future<({Weather? weather, Place? place})> currentWithPlace() async {
    Place? place;
    try {
      final pos = await _position();
      if (pos == null) return (weather: null, place: null);
      place = Place.coarse(pos.latitude, pos.longitude);
      return (
        weather: await fetch(place.lat, place.lon, DateTime.now()),
        place: place,
      );
    } on Exception catch (e) {
      debugPrint('počasie: $e');
      return (weather: null, place: place);
    }
  }

  /// Počasie v minulosti (úlovok uložený bez signálu).
  /// Open-Meteo vracia hodinové hodnoty; vyberie sa hodina úlovku.
  Future<Weather?> at(Place place, DateTime when) async {
    final age = DateTime.now().difference(when);
    if (age.isNegative || age > const Duration(days: 90)) return null;
    final res = await http
        .get(pastUrl(place, when))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    return parseHourly(jsonDecode(res.body) as Map<String, dynamic>, when);
  }

  static Uri pastUrl(Place p, DateTime when) {
    final days = DateTime.now().difference(when).inDays + 1;
    return Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': p.lat.toStringAsFixed(2),
      'longitude': p.lon.toStringAsFixed(2),
      'hourly':
          'temperature_2m,pressure_msl,wind_speed_10m,'
          'wind_direction_10m,cloud_cover',
      'past_days': '${days.clamp(1, 92)}',
      'forecast_days': '1',
      'timezone': 'UTC',
    });
  }

  static Weather? parseHourly(Map<String, dynamic> j, DateTime when) {
    final h = j['hourly'] as Map<String, dynamic>?;
    final times = (h?['time'] as List?)?.cast<String>();
    if (h == null || times == null || times.isEmpty) return null;
    final target = when.toUtc();
    var best = 0;
    var bestDiff = 1 << 62;
    for (var i = 0; i < times.length; i++) {
      final t = DateTime.parse('${times[i]}Z');
      final diff = t.difference(target).inMinutes.abs();
      if (diff < bestDiff) {
        best = i;
        bestDiff = diff;
      }
    }
    if (bestDiff > 90) return null;
    double? v(String k, [int? i]) {
      final list = h[k] as List?;
      final idx = i ?? best;
      if (list == null || idx < 0 || idx >= list.length) return null;
      return (list[idx] as num?)?.toDouble();
    }

    final temp = v('temperature_2m');
    final pressure = v('pressure_msl');
    if (temp == null || pressure == null) return null;
    final before = v('pressure_msl', best - 3);
    return Weather(
      tempC: temp,
      pressureHpa: pressure,
      pressureTrend: before == null
          ? null
          : double.parse((pressure - before).toStringAsFixed(1)),
      windKmh: v('wind_speed_10m'),
      windDirDeg: v('wind_direction_10m'),
      cloudPct: v('cloud_cover'),
      moonPhase: moonPhaseOf(when),
    );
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
