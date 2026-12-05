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
    if (c.weightKg != null && (best == null || c.weightKg! > best.weightKg!)) {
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
