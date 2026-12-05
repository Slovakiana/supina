import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models.dart';

/// Rozhranie k dátam appky.
///
/// [SupinaRepository] drží načítané dáta v pamäti (revíry, ryby, úlovky,
/// rybárov), aby obrazovky mohli čítať synchrónne. Implementácie:
/// [MockRepository] (ukážkové dáta, testy) a `SupabaseRepository` (ostrá).
abstract class SupinaRepository extends ChangeNotifier {
  // ---------- prihlásenie ----------
  Angler? get currentAngler;

  Future<void> signIn({required String email, required String password});

  /// Vráti `true`, ak je rybár hneď prihlásený, `false`, ak musí najprv
  /// potvrdiť e-mail.
  Future<bool> signUp({
    required String email,
    required String password,
    required String name,
  });

  Future<void> signOut();

  /// Znova načíta dáta zo servera.
  Future<void> refresh();

  // ---------- zápisy ----------
  Future<Water> addWater({
    required String name,
    required WaterType type,
    String? location,
  });

  /// Zapíše úlovok už známej ryby.
  Future<Catch> addCatch({
    required String fishId,
    required FishSide side,
    required String photoPath,
    double? weightKg,
    double? lengthCm,
    String? note,
  });

  /// Zapíše prvý úlovok novej ryby a pomenuje ju.
  Future<Fish> addNewFish({
    required String name,
    required String species,
    required String waterId,
    required FishSide side,
    required String photoPath,
    double? weightKg,
    double? lengthCm,
    String? note,
  });

  /// Zmaže vlastný úlovok (aj jeho fotku). Ak to bol posledný úlovok
  /// ryby, zmizne aj ryba.
  Future<void> deleteCatch(String catchId);

  /// Pridá alebo odoberie „páči sa mi“ prihláseného rybára.
  Future<void> toggleLike(String catchId);

  /// Načíta komentáre k úlovku (od najstaršieho).
  Future<List<Comment>> loadComments(String catchId);

  Future<Comment> addComment(String catchId, String body);

  Future<void> deleteComment(Comment comment);

  /// Zmení meno a/alebo profilovú fotku prihláseného rybára.
  Future<void> updateProfile({String? name, String? avatarLocalPath});

  // ---------- cache a čítanie ----------
  @protected
  final anglerCache = <String, Angler>{};

  /// Úlovok → rybári, ktorým sa páči.
  @protected
  final likeCache = <String, Set<String>>{};

  /// Úlovok → počet komentárov.
  @protected
  final commentCountCache = <String, int>{};
  @protected
  final waterCache = <String, Water>{};
  @protected
  final fishCache = <String, Fish>{};
  @protected
  final catchCache = <String, Catch>{};

  @protected
  void clearCache() {
    anglerCache.clear();
    waterCache.clear();
    fishCache.clear();
    catchCache.clear();
    likeCache.clear();
    commentCountCache.clear();
  }

  /// Odstráni úlovok z cache; ak ryba ostala bez úlovkov, aj rybu.
  @protected
  void removeCatchFromCache(String catchId) {
    final c = catchCache.remove(catchId);
    likeCache.remove(catchId);
    commentCountCache.remove(catchId);
    if (c != null && !catchCache.values.any((x) => x.fishId == c.fishId)) {
      fishCache.remove(c.fishId);
    }
  }

  Catch? catchById(String id) => catchCache[id];

  Fish? maybeFish(String id) => fishCache[id];

  int likeCount(String catchId) => likeCache[catchId]?.length ?? 0;

  bool isLikedByMe(String catchId) =>
      likeCache[catchId]?.contains(currentAngler?.id) ?? false;

  int commentCount(String catchId) => commentCountCache[catchId] ?? 0;

  List<Angler> get anglers => anglerCache.values.toList();

  int fishCountNamedBy(String anglerId) =>
      fishCache.values.where((f) => f.namedById == anglerId).length;

  List<Water> get waters =>
      waterCache.values.toList()..sort((a, b) => a.name.compareTo(b.name));

  Water waterById(String id) => waterCache[id]!;

  List<Fish> fishInWater(String waterId) =>
      fishCache.values.where((f) => f.waterId == waterId).toList()
        ..sort((a, b) => a.name.compareTo(b.name));

  Fish fishById(String id) => fishCache[id]!;

  Angler anglerById(String id) =>
      anglerCache[id] ?? Angler(id: id, name: 'Rybár');

  List<Catch> _sorted(Iterable<Catch> c) =>
      c.toList()..sort((a, b) => b.caughtAt.compareTo(a.caughtAt));

  List<Catch> get feed => _sorted(catchCache.values);

  List<Catch> catchesOfFish(String fishId) =>
      _sorted(catchCache.values.where((c) => c.fishId == fishId));

  List<Catch> catchesOfAngler(String anglerId) =>
      _sorted(catchCache.values.where((c) => c.anglerId == anglerId));

  final _rnd = Random();

  /// Porovná fotku so známymi rybami v revíri a vráti najpodobnejšie.
  ///
  /// DEMO: skutočné rozpoznávanie podľa šupín zatiaľ nie je. Vraciame ryby
  /// z rovnakého revíru a druhu s náhodnou podobnosťou.
  /// Rozpozná rybu z fotky. Základná verzia je demo (náhodná podobnosť);
  /// `SupabaseRepository` volá mozog Šupiny, ak je nastavený `BRAIN_URL`.
  Future<MatchResult> findMatches({
    required String photoPath,
    required String waterId,
    required String species,
    required FishSide side,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final candidates =
        fishInWater(waterId)
            .where((f) => f.species == species)
            .map(
              (f) => MatchCandidate(
                fish: f,
                score: 0.4 + _rnd.nextDouble() * 0.55,
              ),
            )
            .toList()
          ..sort((a, b) => b.score.compareTo(a.score));
    final top = candidates.take(3).toList();
    return MatchResult(
      candidates: top,
      brainSaidNew: top.isEmpty,
      model: 'demo',
    );
  }

  /// Všetky ryby druhu v revíri ako kandidáti na ručný výber (keď mozog
  /// nie je dostupný).
  List<MatchCandidate> manualCandidates(String waterId, String species) =>
      fishInWater(waterId)
          .where((f) => f.species == species)
          .map((f) => MatchCandidate(fish: f, score: 0))
          .toList();

  /// Uloží, čo mozog navrhol a čo rybár zvolil (učenie mozgu).
  Future<void> recordMatchFeedback({
    required MatchResult result,
    required String? catchId,
    required String? chosenFishId,
    required bool choseNew,
  }) async {}
}
