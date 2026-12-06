import 'dart:io';

import '../models.dart';
import 'repository.dart';

/// Ukážkové dáta v pamäti; používajú ich testy a režim bez servera.
class MockRepository extends SupinaRepository {
  /// Testy: zápisy zlyhajú ako bez signálu.
  bool simulateOffline = false;

  MockRepository() {
    _seed();
  }

  /// Upozornenia všetkých rybárov (ako tabuľka v databáze).
  final _allNotifications = <String, List<AppNotification>>{};

  /// Rovnaké pravidlá ako triggery v databáze.
  void _notify(
    String? user,
    NotificationKind kind,
    String actor,
    String catchId, {
    DateTime? at,
  }) {
    if (user == null || user == actor) return;
    final list = _allNotifications.putIfAbsent(user, () => []);
    if (kind == NotificationKind.like &&
        list.any(
          (n) => n.kind == kind && n.actorId == actor && n.catchId == catchId,
        )) {
      return;
    }
    list.add(
      AppNotification(
        id: _id('n'),
        kind: kind,
        actorId: actor,
        catchId: catchId,
        fishId: catchCache[catchId]!.fishId,
        createdAt: at ?? DateTime.now(),
      ),
    );
  }

  void _notifyRecatch(Catch c) {
    final users = {
      for (final x in catchCache.values)
        if (x.fishId == c.fishId && x.id != c.id) x.anglerId,
      fishCache[c.fishId]?.namedById,
    };
    for (final u in users) {
      _notify(u, NotificationKind.recatch, c.anglerId, c.id, at: c.caughtAt);
    }
  }

  void _loadNotifications() {
    notificationCache
      ..clear()
      ..addAll(_allNotifications[_current?.id] ?? const []);
  }

  @override
  Future<void> markNotificationsRead() async {
    final list = _allNotifications[_current?.id];
    if (list != null) {
      for (var i = 0; i < list.length; i++) {
        list[i] = list[i].markRead();
      }
    }
    await super.markNotificationsRead();
  }

  Angler? _current;
  int _nextId = 100;

  String _id(String prefix) => '$prefix${_nextId++}';

  void _seed() {
    for (final a in const [
      Angler(id: 'a1', name: 'Jozef'),
      Angler(id: 'a2', name: 'Peter'),
      Angler(id: 'a3', name: 'Marek'),
    ]) {
      anglerCache[a.id] = a;
    }
    for (final w in const [
      Water(
        id: 'w1',
        name: 'Kaprové jazero Pohoda',
        type: WaterType.private,
        location: 'Senec',
        carpMaxCm: 70,
        rulesNote: 'Len chyť a pusť, podložka a dezinfekcia povinné.',
        createdById: 'a1',
      ),
      Water(
        id: 'w2',
        name: 'Štrkovisko Číčov',
        type: WaterType.union,
        location: 'Číčov',
        code: '2-0420-1-1',
      ),
    ]) {
      waterCache[w.id] = w;
    }
    for (final f in [
      Fish(
        id: 'f1',
        waterId: 'w1',
        species: 'Kapor lysec',
        name: 'Matilda',
        namedById: 'a1',
      ),
      Fish(
        id: 'f2',
        waterId: 'w1',
        species: 'Kapor lysec',
        name: 'Jazvec',
        namedById: 'a2',
      ),
      Fish(
        id: 'f3',
        waterId: 'w2',
        species: 'Amur',
        name: 'Zelený blesk',
        namedById: 'a3',
      ),
    ]) {
      fishCache[f.id] = f;
    }
    final now = DateTime.now();
    for (final c in [
      Catch(
        id: 'c1',
        fishId: 'f1',
        anglerId: 'a1',
        caughtAt: now.subtract(const Duration(days: 400)),
        side: FishSide.left,
        weightKg: 14.2,
        lengthCm: 82,
      ),
      Catch(
        id: 'c2',
        fishId: 'f1',
        anglerId: 'a2',
        caughtAt: now.subtract(const Duration(days: 120)),
        side: FishSide.left,
        weightKg: 15.8,
        lengthCm: 84,
      ),
      Catch(
        id: 'c3',
        fishId: 'f2',
        anglerId: 'a2',
        caughtAt: now.subtract(const Duration(days: 30)),
        side: FishSide.right,
        weightKg: 11.0,
        lengthCm: 76,
      ),
      Catch(
        id: 'c4',
        fishId: 'f3',
        anglerId: 'a3',
        caughtAt: now.subtract(const Duration(days: 3)),
        side: FishSide.left,
        weightKg: 18.5,
        lengthCm: 110,
      ),
      // Marek chytil Petrovho Jazveca (Peter dostane upozornenie).
      Catch(
        id: 'c5',
        fishId: 'f2',
        anglerId: 'a3',
        caughtAt: now.subtract(const Duration(hours: 5)),
        side: FishSide.right,
        weightKg: 11.6,
        lengthCm: 77,
        extras: const CatchExtras(released: true),
      ),
    ]) {
      catchCache[c.id] = c;
    }
    // Peter chytil Jozefovu Matildu; Marek dal lajk a Jozef komentár Petrovi.
    _notifyRecatch(catchCache['c2']!);
    _notifyRecatch(catchCache['c5']!);
    likeCache['c3'] = {'a3'};
    _notify(
      'a2',
      NotificationKind.like,
      'a3',
      'c3',
      at: now.subtract(const Duration(days: 2)),
    );
    _comments.add(
      Comment(
        id: 'k1',
        catchId: 'c2',
        authorId: 'a1',
        body: 'Tak predsa si ju chytil!',
        createdAt: now.subtract(const Duration(days: 1)),
      ),
    );
    commentCountCache['c2'] = 1;
    _notify(
      'a2',
      NotificationKind.comment,
      'a1',
      'c2',
      at: now.subtract(const Duration(days: 1)),
    );
  }

  @override
  Angler? get currentAngler => _current;

  void _signInAs(String name) {
    final existing = anglerCache.values.where(
      (a) => a.name.toLowerCase() == name.toLowerCase(),
    );
    if (existing.isNotEmpty) {
      _current = existing.first;
    } else {
      final id = _id('a');
      _current = anglerCache[id] = Angler(id: id, name: name);
    }
    _loadNotifications();
    notifyListeners();
  }

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async => _signInAs(email.split('@').first);

  @override
  Future<bool> signUp({
    required String email,
    required String password,
    required String name,
  }) async {
    _signInAs(name);
    return true;
  }

  @override
  Future<void> signOut() async {
    _current = null;
    notifyListeners();
  }

  @override
  Future<void> refresh() async {}

  @override
  Future<Water> updateWaterRules(Water w) async {
    waterCache[w.id] = w;
    notifyListeners();
    return w;
  }

  @override
  Future<Water> addWater({
    required String name,
    required WaterType type,
    String? location,
  }) async {
    final w = Water(
      id: _id('w'),
      name: name,
      type: type,
      location: location ?? '',
      createdById: currentAngler?.id,
    );
    waterCache[w.id] = w;
    notifyListeners();
    return w;
  }

  @override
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
  }) async {
    if (simulateOffline) throw const SocketException('Žiadny signál');
    final existing = catchCache[catchId];
    if (existing != null) return existing; // opakované odoslanie
    final c = Catch(
      id: catchId ?? _id('c'),
      isPrivate: isPrivate,
      fishId: fishId,
      anglerId: _current!.id,
      caughtAt: caughtAt ?? DateTime.now(),
      side: side,
      photoPath: photoPath,
      weightKg: weightKg,
      lengthCm: lengthCm,
      note: note,
      extras: extras,
    );
    catchCache[c.id] = c;
    if (!c.isPrivate) _notifyRecatch(c);
    notifyListeners();
    return c;
  }

  @override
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
  }) async {
    if (simulateOffline) throw const SocketException('Žiadny signál');
    final existing = catchCache[catchId];
    if (existing != null) return fishCache[existing.fishId]!;
    final f = Fish(
      id: _id('f'),
      waterId: waterId,
      species: species,
      name: name,
      namedById: _current!.id,
    );
    fishCache[f.id] = f;
    await addCatch(
      fishId: f.id,
      side: side,
      photoPath: photoPath,
      weightKg: weightKg,
      lengthCm: lengthCm,
      note: note,
      extras: extras,
      caughtAt: caughtAt,
      catchId: catchId,
      isPrivate: isPrivate,
    );
    return f;
  }

  final _comments = <Comment>[];

  @override
  Future<void> deleteCatch(String catchId) async {
    final c = catchCache[catchId];
    if (c == null || c.anglerId != _current?.id) {
      throw StateError('Môžeš zmazať len svoj úlovok.');
    }
    _comments.removeWhere((x) => x.catchId == catchId);
    removeCatchFromCache(catchId);
    notifyListeners();
  }

  @override
  Future<void> toggleLike(String catchId) async {
    final likes = likeCache.putIfAbsent(catchId, () => <String>{});
    final me = _current!.id;
    if (!likes.remove(me)) {
      likes.add(me);
      _notify(
        catchCache[catchId]?.anglerId,
        NotificationKind.like,
        me,
        catchId,
      );
    }
    notifyListeners();
  }

  @override
  Future<List<Comment>> loadComments(String catchId) async =>
      _comments
          .where((c) => c.catchId == catchId && !isBlocked(c.authorId))
          .toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  @override
  Future<Comment> addComment(String catchId, String body) async {
    final c = Comment(
      id: _id('k'),
      catchId: catchId,
      authorId: _current!.id,
      body: body,
      createdAt: DateTime.now(),
    );
    _comments.add(c);
    commentCountCache[catchId] = commentCount(catchId) + 1;
    _notify(
      catchCache[catchId]?.anglerId,
      NotificationKind.comment,
      c.authorId,
      catchId,
    );
    notifyListeners();
    return c;
  }

  @override
  Future<void> deleteComment(Comment comment) async {
    _comments.removeWhere((c) => c.id == comment.id);
    commentCountCache[comment.catchId] = commentCount(comment.catchId) - 1;
    notifyListeners();
  }

  @override
  Future<void> updateProfile({String? name, String? avatarLocalPath}) async {
    final me = _current!;
    _current = anglerCache[me.id] = Angler(
      id: me.id,
      name: name ?? me.name,
      avatarUrl: avatarLocalPath ?? me.avatarUrl,
    );
    notifyListeners();
  }

  @override
  Future<void> updateCatch(
    String catchId, {
    double? weightKg,
    double? lengthCm,
    String? note,
    required CatchExtras extras,
    bool? isPrivate,
  }) async {
    final c = catchCache[catchId]!;
    catchCache[catchId] = c.copyWith(
      isPrivate: isPrivate,
      weightKg: weightKg,
      lengthCm: lengthCm,
      note: note,
      extras: extras,
      clearWeight: weightKg == null,
      clearLength: lengthCm == null,
      clearNote: note == null,
    );
    notifyListeners();
  }

  @override
  Future<void> renameFish(String fishId, String name) async {
    final f = fishCache[fishId]!;
    if (!canRename(f)) {
      throw StateError('Rybu môže premenovať len ten, kto ju pomenoval.');
    }
    fishCache[fishId] = Fish(
      id: f.id,
      waterId: f.waterId,
      species: f.species,
      name: name,
      namedById: f.namedById,
    );
    notifyListeners();
  }

  /// Nahlásenia (v deme len v pamäti, na kontrolu v testoch).
  final reports = <String>[];

  @override
  Future<void> report({
    String? catchId,
    String? commentId,
    String? anglerId,
    required String reason,
  }) async {
    reports.add('${catchId ?? commentId ?? anglerId}: $reason');
  }

  @override
  Future<void> setBlocked(String anglerId, bool blocked) async {
    blocked ? blockedCache.add(anglerId) : blockedCache.remove(anglerId);
    notifyListeners();
  }

  @override
  Future<void> deleteAccount() async {
    final me = _current!.id;
    for (final id
        in catchCache.values
            .where((c) => c.anglerId == me)
            .map((c) => c.id)
            .toList()) {
      removeCatchFromCache(id);
    }
    anglerCache.remove(me);
    _current = null;
    notifyListeners();
  }
}
