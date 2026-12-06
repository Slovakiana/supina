import '../models.dart';
import 'repository.dart';

/// Štatistiky rybára.
class AnglerStats {
  AnglerStats({
    required this.catches,
    required this.distinctFish,
    required this.namedFish,
    required this.likesReceived,
    this.record,
  });
  final int catches;
  final int distinctFish;
  final int namedFish;
  final int likesReceived;

  /// Najťažší úlovok.
  final Catch? record;
}

AnglerStats anglerStats(SupinaRepository repo, String anglerId) {
  final catches = repo.catchesOfAngler(anglerId);
  return AnglerStats(
    catches: catches.length,
    distinctFish: catches.map((c) => c.fishId).toSet().length,
    namedFish: repo.fishCountNamedBy(anglerId),
    likesReceived: catches.fold(0, (s, c) => s + repo.likeCount(c.id)),
    record: heaviest(catches),
  );
}

Catch? heaviest(Iterable<Catch> catches) {
  Catch? best;
  for (final c in catches) {
    // Odhad bez váhy sa do rekordov nepočíta.
    if (c.weightKg != null &&
        !c.extras.weightEstimated &&
        (best == null || c.weightKg! > best.weightKg!)) {
      best = c;
    }
  }
  return best;
}

class AnglerCount {
  const AnglerCount(this.angler, this.count);
  final Angler angler;
  final int count;
}

class FishCount {
  const FishCount(this.fish, this.count);
  final Fish fish;
  final int count;
}

/// Rebríčky jedného revíru.
class WaterLeaderboard {
  WaterLeaderboard({
    required this.heaviest,
    required this.topAnglers,
    required this.mostCaught,
    required this.totalCatches,
  });

  /// Najťažšie úlovky – každá ryba len raz, s jej rekordnou váhou.
  final List<Catch> heaviest;
  final List<AnglerCount> topAnglers;
  final List<FishCount> mostCaught;
  final int totalCatches;
}

WaterLeaderboard waterLeaderboard(
  SupinaRepository repo,
  String waterId, {
  int limit = 10,
}) {
  final fish = repo.fishInWater(waterId);
  final catches = [for (final f in fish) ...repo.catchesOfFish(f.id)];

  final records = <Catch>[
    for (final f in fish) ?heaviest(repo.catchesOfFish(f.id)),
  ]..sort((a, b) => b.weightKg!.compareTo(a.weightKg!));

  final perAngler = <String, int>{};
  for (final c in catches) {
    perAngler[c.anglerId] = (perAngler[c.anglerId] ?? 0) + 1;
  }
  final topAnglers = [
    for (final e in perAngler.entries)
      AnglerCount(repo.anglerById(e.key), e.value),
  ]..sort((a, b) => b.count.compareTo(a.count));

  final mostCaught = [
    for (final f in fish) FishCount(f, repo.catchesOfFish(f.id).length),
  ]..sort((a, b) => b.count.compareTo(a.count));

  return WaterLeaderboard(
    heaviest: records.take(limit).toList(),
    topAnglers: topAnglers.take(limit).toList(),
    mostCaught: mostCaught.where((f) => f.count > 1).take(limit).toList(),
    totalCatches: catches.length,
  );
}

/// Kluby podľa váhy kapra (kg), ktoré rybári radi zbierajú.
const weightClubs = [10, 15, 20, 25, 30, 35, 40];

/// Moja sezóna: prehľad úlovkov rybára za kalendárny rok.
class SeasonStats {
  SeasonStats({
    required this.year,
    required this.catches,
    required this.distinctFish,
    required this.namedFish,
    required this.recaptures,
    required this.released,
    required this.totalKg,
    this.seasonBest,
    this.personalBest,
    this.nextClub,
    this.topBait,
    this.bestMonth,
    this.weather,
  });
  final int year;
  final List<Catch> catches;
  final int distinctFish;
  final int namedFish;

  /// Úlovky rýb, ktoré už predtým niekto chytil (aj ja).
  final int recaptures;
  final int released;
  final double totalKg;
  final Catch? seasonBest;
  final Catch? personalBest;

  /// Najbližší váhový klub nad osobným rekordom (kg).
  final int? nextClub;
  final (String, int)? topBait;

  /// Mesiac (1–12) s najviac úlovkami a ich počet.
  final (int, int)? bestMonth;

  /// Kedy beru: priemer z úlovkov s počasím (aspoň 3).
  final WeatherInsight? weather;

  double? get toNextClubKg =>
      nextClub == null ? null : nextClub! - (personalBest?.weightKg ?? 0);
}

/// Čo mali spoločné úlovky z pohľadu počasia.
class WeatherInsight {
  const WeatherInsight({
    required this.samples,
    required this.avgPressure,
    required this.avgTemp,
    required this.trend,
    required this.moon,
  });
  final int samples;
  final double avgPressure;
  final double avgTemp;

  /// Najčastejší trend tlaku: „klesá“, „stály“, „stúpa“ (alebo prázdne).
  final String trend;

  /// Najčastejšia fáza mesiaca.
  final String moon;
}

SeasonStats seasonStats(SupinaRepository repo, String anglerId, int year) {
  final all = repo.catchesOfAngler(anglerId);
  final season = all.where((c) => c.caughtAt.year == year).toList();
  final pb = heaviest(all);
  final pbKg = pb?.weightKg ?? 0;

  // Opätovné úlovky: ryba mala úlovok pred týmto.
  var recaptures = 0;
  for (final c in season) {
    if (repo
        .catchesOfFish(c.fishId)
        .any((x) => x.caughtAt.isBefore(c.caughtAt))) {
      recaptures++;
    }
  }

  (K, int)? top<K>(Iterable<K> items) {
    final counts = <K, int>{};
    for (final i in items) {
      counts[i] = (counts[i] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    final best = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
    return (best.key, best.value);
  }

  final withWeather = [
    for (final c in all)
      if (c.extras.weather != null) c.extras.weather!,
  ];
  WeatherInsight? insight;
  if (withWeather.length >= 3) {
    double avg(double Function(Weather) f) =>
        withWeather.map(f).reduce((a, b) => a + b) / withWeather.length;
    insight = WeatherInsight(
      samples: withWeather.length,
      avgPressure: avg((w) => w.pressureHpa),
      avgTemp: avg((w) => w.tempC),
      trend:
          top(
            withWeather
                .map((w) => w.pressureTrendLabel)
                .where((t) => t.isNotEmpty),
          )?.$1 ??
          '',
      moon: top(withWeather.map((w) => w.moonLabel))!.$1,
    );
  }

  final namedIds = {for (final f in repo.fishNamedBy(anglerId)) f.id};
  return SeasonStats(
    year: year,
    catches: season,
    distinctFish: season.map((c) => c.fishId).toSet().length,
    namedFish: season
        .where(
          (c) =>
              namedIds.contains(c.fishId) &&
              repo.catchesOfFish(c.fishId).last.id == c.id,
        )
        .length,
    recaptures: recaptures,
    released: season.where((c) => c.extras.released == true).length,
    totalKg: season.fold(0.0, (s, c) => s + (c.weightKg ?? 0)),
    seasonBest: heaviest(season),
    personalBest: pb,
    nextClub: weightClubs.where((k) => k > pbKg).firstOrNull,
    topBait: top(season.map((c) => c.extras.bait).whereType<String>()),
    bestMonth: top(season.map((c) => c.caughtAt.month)),
    weather: insight,
  );
}

/// Rast ryby medzi prvým a posledným meraním.
class Growth {
  const Growth({required this.delta, required this.days});

  /// O koľko narástla (kg alebo cm), môže byť aj záporné.
  final double delta;
  final int days;

  /// Prepočet na rok; null, ak merania delí menej ako mesiac.
  double? get perYear => days < 30 ? null : delta * 365 / days;
}

/// [points] sú (dátum, hodnota); vráti null pri menej ako dvoch meraniach.
Growth? growthOf(List<(DateTime, double)> points) {
  if (points.length < 2) return null;
  final s = [...points]..sort((a, b) => a.$1.compareTo(b.$1));
  return Growth(
    delta: s.last.$2 - s.first.$2,
    days: s.last.$1.difference(s.first.$1).inDays,
  );
}
