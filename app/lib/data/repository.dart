import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models.dart';
import 'offline_queue.dart';
import 'weather.dart';
import '../l10n.dart';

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

  /// Uloží pravidlá revíru (číslo, horná lovná miera, poznámka).
  /// Smie len ten, kto revír založil.
  Future<Water> updateWaterRules(Water w);

  /// Zapíše úlovok už známej ryby.
  Future<Catch> addCatch({
    required String fishId,
    required FishSide side,
    required String photoPath,
    double? weightKg,
    double? lengthCm,
    String? note,
    CatchExtras extras = const CatchExtras(),
    DateTime? caughtAt,
    String? catchId,
    bool isPrivate = false,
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
    CatchExtras extras = const CatchExtras(),
    DateTime? caughtAt,
    String? catchId,
    bool isPrivate = false,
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

  /// Upraví údaje vlastného úlovku (fotka a ryba sa nemenia).
  Future<void> updateCatch(
    String catchId, {
    double? weightKg,
    double? lengthCm,
    String? note,
    required CatchExtras extras,
    bool? isPrivate,
  });

  /// Premenuje rybu (len ten, kto ju pomenoval).
  Future<void> renameFish(String fishId, String name);

  /// Nahlási nevhodný úlovok, komentár alebo rybára.
  Future<void> report({
    String? catchId,
    String? commentId,
    String? anglerId,
    required String reason,
  });

  /// Zablokuje (alebo odblokuje) rybára: jeho úlovky a komentáre sa
  /// prihlásenému rybárovi nezobrazia.
  Future<void> setBlocked(String anglerId, bool blocked);

  /// Natrvalo zmaže účet prihláseného rybára, jeho úlovky a fotky.
  Future<void> deleteAccount();

  // ---------- úlovky bez signálu ----------

  /// Kam sa ukladá fronta; `main` nastaví súbor v telefóne.
  PendingStore pendingStore = MemoryPendingStore();

  final _pending = <PendingCatch>[];
  Timer? _retry;
  bool _syncing = false;

  /// Úlovky, ktoré čakajú na odoslanie (najstarší prvý).
  List<PendingCatch> get pending => List.unmodifiable(_pending);

  /// Appka nemá spojenie so serverom (zobrazuje uložené dáta).
  bool get offline => false;

  /// Je chyba len výpadok siete?
  bool isOfflineError(Object e) => isNetworkError(e);

  /// Načíta frontu z telefónu a skúsi ju odoslať.
  Future<void> loadPending() async {
    _pending
      ..clear()
      ..addAll(await pendingStore.load());
    notifyListeners();
    if (_pending.isNotEmpty) unawaited(syncPending());
  }

  /// Odloží úlovok, kým nebude signál.
  Future<PendingCatch> enqueue(PendingCatch item) async {
    final kept = item.copyWith(
      photoPath: await pendingStore.keepPhoto(item.id, item.photoPath),
    );
    _pending.add(kept);
    await pendingStore.save(_pending);
    _scheduleRetry();
    notifyListeners();
    return kept;
  }

  /// Zahodí čakajúci úlovok (napr. keď ho server odmietol).
  Future<void> discardPending(String id) async {
    final i = _pending.indexWhere((p) => p.id == id);
    if (i < 0) return;
    final p = _pending.removeAt(i);
    await pendingStore.save(_pending);
    await pendingStore.dropPhoto(p.photoPath);
    notifyListeners();
  }

  /// Zabudne frontu v pamäti (relácia skončila); v telefóne ostane
  /// pre toho istého rybára, ďalší rybár ju neuvidí.
  void forgetPendingInMemory() {
    _pending.clear();
    _retry?.cancel();
  }

  /// Zahodí celú frontu (odhlásenie: úlovky patria tomuto rybárovi).
  Future<void> clearPending() async {
    for (final p in [..._pending]) {
      await pendingStore.dropPhoto(p.photoPath);
    }
    _pending.clear();
    _retry?.cancel();
    await pendingStore.save(_pending);
    notifyListeners();
  }

  void _scheduleRetry() {
    _retry?.cancel();
    if (!_pending.any((p) => p.error == null)) return;
    _retry = Timer.periodic(const Duration(seconds: 45), (_) => syncPending());
  }

  /// Zistí počasie v čase úlovku, ak chýba (úlovok bez signálu).
  /// V testoch je null.
  Future<Weather?> Function(Place place, DateTime when)? weatherAt;

  Future<PendingCatch> _withWeather(PendingCatch p) async {
    final place = p.place;
    final fetch = weatherAt;
    if (p.extras.weather != null || place == null || fetch == null) return p;
    try {
      final w = await fetch(place, p.caughtAt);
      return w == null ? p : p.copyWith(extras: p.extras.copyWith(weather: w));
    } on Exception {
      return p; // počasie nie je dôležitejšie ako úlovok
    }
  }

  /// Odošle čakajúce úlovky. Vráti, koľko sa podarilo.
  ///
  /// Pri výpadku siete prestane a skúsi neskôr. Ak server úlovok odmietne
  /// z iného dôvodu, ostane vo fronte s chybou a rybár rozhodne.
  Future<int> syncPending({bool retryFailed = false}) async {
    if (_syncing || _pending.isEmpty || currentAngler == null) return 0;
    _syncing = true;
    var sent = 0;
    try {
      for (final queued in [..._pending]) {
        if (queued.error != null && !retryFailed) continue;
        try {
          final p = await _withWeather(queued);
          if (p.isNewFish) {
            await addNewFish(
              name: p.newFishName!,
              species: p.species,
              waterId: p.waterId,
              side: p.side,
              photoPath: p.photoPath,
              weightKg: p.weightKg,
              lengthCm: p.lengthCm,
              note: p.note,
              extras: p.extras,
              caughtAt: p.caughtAt,
              catchId: p.id,
              isPrivate: p.isPrivate,
            );
          } else {
            await addCatch(
              fishId: p.fishId!,
              side: p.side,
              photoPath: p.photoPath,
              weightKg: p.weightKg,
              lengthCm: p.lengthCm,
              note: p.note,
              extras: p.extras,
              caughtAt: p.caughtAt,
              catchId: p.id,
              isPrivate: p.isPrivate,
            );
          }
          _pending.removeWhere((x) => x.id == p.id);
          await pendingStore.dropPhoto(p.photoPath);
          sent++;
        } catch (e) {
          if (isOfflineError(e)) break;
          final i = _pending.indexWhere((x) => x.id == queued.id);
          if (i >= 0) _pending[i] = queued.copyWith(error: '$e');
        }
      }
      await pendingStore.save(_pending);
    } finally {
      _syncing = false;
      _scheduleRetry();
      notifyListeners();
    }
    return sent;
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  bool canRename(Fish f) => f.namedById == currentAngler?.id;

  /// Pravidlá revíru upravuje ten, kto ho založil.
  bool canEditWater(Water w) =>
      w.createdById != null && w.createdById == currentAngler?.id;

  bool isBlocked(String anglerId) => blockedCache.contains(anglerId);

  List<Angler> get blockedAnglers =>
      blockedCache.map(anglerById).toList()
        ..sort((a, b) => a.name.compareTo(b.name));

  // ---------- cache a čítanie ----------
  @protected
  final anglerCache = <String, Angler>{};

  /// Úlovok → rybári, ktorým sa páči.
  @protected
  final likeCache = <String, Set<String>>{};

  /// Úlovok → počet lajkov zo servera (inak počet v [likeCache]).
  @protected
  final likeCountCache = <String, int>{};

  /// Úlovok → počet komentárov.
  @protected
  final commentCountCache = <String, int>{};
  @protected
  final waterCache = <String, Water>{};
  @protected
  final fishCache = <String, Fish>{};
  @protected
  final catchCache = <String, Catch>{};

  /// Rybári, ktorých prihlásený rybár zablokoval.
  @protected
  final blockedCache = <String>{};

  /// Upozornenia prihláseného rybára.
  @protected
  final notificationCache = <AppNotification>[];

  @protected
  void clearCache() {
    anglerCache.clear();
    waterCache.clear();
    fishCache.clear();
    catchCache.clear();
    likeCache.clear();
    likeCountCache.clear();
    commentCountCache.clear();
    blockedCache.clear();
    notificationCache.clear();
  }

  /// Odstráni úlovok z cache; ak ryba ostala bez úlovkov, aj rybu.
  @protected
  void removeCatchFromCache(String catchId) {
    final c = catchCache.remove(catchId);
    likeCache.remove(catchId);
    likeCountCache.remove(catchId);
    commentCountCache.remove(catchId);
    if (c != null && !catchCache.values.any((x) => x.fishId == c.fishId)) {
      fishCache.remove(c.fishId);
    }
  }

  Catch? catchById(String id) => catchCache[id];

  /// Upozornenia (najnovšie prvé) bez zablokovaných a zmazaných úlovkov.
  List<AppNotification> get notifications =>
      notificationCache
          .where(
            (n) =>
                !blockedCache.contains(n.actorId) &&
                catchCache.containsKey(n.catchId) &&
                fishCache.containsKey(n.fishId),
          )
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  int get unreadNotifications => notifications.where((n) => !n.read).length;

  /// Označí všetky upozornenia ako prečítané.
  Future<void> markNotificationsRead() async {
    for (var i = 0; i < notificationCache.length; i++) {
      notificationCache[i] = notificationCache[i].markRead();
    }
    notifyListeners();
  }

  Fish? maybeFish(String id) => fishCache[id];

  int likeCount(String catchId) =>
      likeCountCache[catchId] ?? likeCache[catchId]?.length ?? 0;

  bool isLikedByMe(String catchId) =>
      likeCache[catchId]?.contains(currentAngler?.id) ?? false;

  int commentCount(String catchId) => commentCountCache[catchId] ?? 0;

  List<Angler> get anglers => anglerCache.values.toList();

  int fishCountNamedBy(String anglerId) => fishNamedBy(anglerId).length;

  List<Fish> fishNamedBy(String anglerId) =>
      fishCache.values.where((f) => f.namedById == anglerId).toList();

  List<Water> get waters =>
      waterCache.values.toList()..sort((a, b) => a.name.compareTo(b.name));

  Water waterById(String id) => waterCache[id]!;
  Water? maybeWater(String id) => waterCache[id];

  /// Údaje denníka, ktoré smie vidieť prihlásený rybár: nástrahu a miesto
  /// cudzieho úlovku len vtedy, keď ich autor zdieľa.
  CatchExtras extrasFor(Catch c) =>
      c.anglerId == currentAngler?.id || c.extras.journalShared
      ? c.extras
      : c.extras.public;

  /// Ryby revíru, ktoré majú aspoň jeden viditeľný úlovok.
  List<Fish> fishInWater(String waterId) =>
      fishCache.values
          .where(
            (f) =>
                f.waterId == waterId &&
                catchCache.values.any((c) => c.fishId == f.id && _visible(c)),
          )
          .toList()
        ..sort((a, b) => a.name.compareTo(b.name));

  Fish fishById(String id) => fishCache[id]!;

  Angler anglerById(String id) =>
      anglerCache[id] ?? Angler(id: id, name: tr('Rybár'));

  List<Catch> _sorted(Iterable<Catch> c) =>
      c.toList()..sort((a, b) => b.caughtAt.compareTo(a.caughtAt));

  /// Feed bez úlovkov zablokovaných rybárov.
  List<Catch> get feed => _sorted(
    catchCache.values.where(
      (c) => !blockedCache.contains(c.anglerId) && _visible(c),
    ),
  );

  /// Cudzí súkromný úlovok sa nezobrazuje (server ho ani nepošle).
  bool _visible(Catch c) => !c.isPrivate || c.anglerId == currentAngler?.id;

  List<Catch> catchesOfFish(String fishId) => _sorted(
    catchCache.values.where((c) => c.fishId == fishId && _visible(c)),
  );

  List<Catch> catchesOfAngler(String anglerId) => _sorted(
    catchCache.values.where((c) => c.anglerId == anglerId && _visible(c)),
  );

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
