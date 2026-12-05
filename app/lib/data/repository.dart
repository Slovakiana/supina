import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models.dart';

/// Rozhranie k dátam. Teraz ho implementuje [MockRepository] s dátami
/// v pamäti; neskôr ho nahradí implementácia volajúca API na Cloudflare.
abstract class SupinaRepository extends ChangeNotifier {
  Angler? get currentAngler;
  Future<void> signIn(String name);
  void signOut();

  List<Water> get waters;
  Water waterById(String id);

  List<Fish> fishInWater(String waterId);
  Fish fishById(String id);

  List<Catch> get feed;
  List<Catch> catchesOfFish(String fishId);
  List<Catch> catchesOfAngler(String anglerId);
  Angler anglerById(String id);

  /// Porovná fotku so známymi rybami v revíri a vráti najpodobnejšie.
  Future<List<MatchCandidate>> findMatches({
    required String photoPath,
    required String waterId,
    required String species,
    required FishSide side,
  });

  /// Zapíše úlovok už známej ryby.
  Future<Catch> addCatch({
    required String fishId,
    required String waterId,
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
}

class MockRepository extends SupinaRepository {
  MockRepository() {
    _seed();
  }

  final _rnd = Random();
  Angler? _current;
  final _anglers = <String, Angler>{};
  final _waters = <Water>[];
  final _fish = <String, Fish>{};
  final _catches = <Catch>[];
  int _nextId = 100;

  String _id(String prefix) => '$prefix${_nextId++}';

  void _seed() {
    for (final a in const [
      Angler(id: 'a1', name: 'Jozef'),
      Angler(id: 'a2', name: 'Peter'),
      Angler(id: 'a3', name: 'Marek'),
    ]) {
      _anglers[a.id] = a;
    }
    _waters.addAll(const [
      Water(
        id: 'w1',
        name: 'Kaprové jazero Pohoda',
        type: WaterType.private,
        location: 'Senec',
      ),
      Water(
        id: 'w2',
        name: 'Štrkovisko Číčov',
        type: WaterType.union,
        location: 'Číčov',
      ),
    ]);
    final fish = [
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
    ];
    for (final f in fish) {
      _fish[f.id] = f;
    }
    final now = DateTime.now();
    _catches.addAll([
      Catch(
        id: 'c1',
        fishId: 'f1',
        anglerId: 'a1',
        waterId: 'w1',
        caughtAt: now.subtract(const Duration(days: 400)),
        side: FishSide.left,
        weightKg: 14.2,
        lengthCm: 82,
      ),
      Catch(
        id: 'c2',
        fishId: 'f1',
        anglerId: 'a2',
        waterId: 'w1',
        caughtAt: now.subtract(const Duration(days: 120)),
        side: FishSide.left,
        weightKg: 15.8,
        lengthCm: 84,
      ),
      Catch(
        id: 'c3',
        fishId: 'f2',
        anglerId: 'a2',
        waterId: 'w1',
        caughtAt: now.subtract(const Duration(days: 30)),
        side: FishSide.right,
        weightKg: 11.0,
        lengthCm: 76,
      ),
      Catch(
        id: 'c4',
        fishId: 'f3',
        anglerId: 'a3',
        waterId: 'w2',
        caughtAt: now.subtract(const Duration(days: 3)),
        side: FishSide.left,
        weightKg: 18.5,
        lengthCm: 110,
      ),
    ]);
  }

  @override
  Angler? get currentAngler => _current;

  @override
  Future<void> signIn(String name) async {
    final existing = _anglers.values.where((a) => a.name == name);
    if (existing.isNotEmpty) {
      _current = existing.first;
    } else {
      final id = _id('a');
      _current = _anglers[id] = Angler(id: id, name: name);
    }
    notifyListeners();
  }

  @override
  void signOut() {
    _current = null;
    notifyListeners();
  }

  @override
  List<Water> get waters => List.unmodifiable(_waters);

  @override
  Water waterById(String id) => _waters.firstWhere((w) => w.id == id);

  @override
  List<Fish> fishInWater(String waterId) =>
      _fish.values.where((f) => f.waterId == waterId).toList();

  @override
  Fish fishById(String id) => _fish[id]!;

  @override
  Angler anglerById(String id) => _anglers[id]!;

  List<Catch> _sorted(Iterable<Catch> c) =>
      c.toList()..sort((a, b) => b.caughtAt.compareTo(a.caughtAt));

  @override
  List<Catch> get feed => _sorted(_catches);

  @override
  List<Catch> catchesOfFish(String fishId) =>
      _sorted(_catches.where((c) => c.fishId == fishId));

  @override
  List<Catch> catchesOfAngler(String anglerId) =>
      _sorted(_catches.where((c) => c.anglerId == anglerId));

  @override
  Future<List<MatchCandidate>> findMatches({
    required String photoPath,
    required String waterId,
    required String species,
    required FishSide side,
  }) async {
    // DEMO: skutočné rozpoznávanie podľa šupín zatiaľ nie je. Vraciame ryby
    // z rovnakého revíru a druhu s náhodnou podobnosťou.
    await Future<void>.delayed(const Duration(milliseconds: 900));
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
    return candidates.take(3).toList();
  }

  @override
  Future<Catch> addCatch({
    required String fishId,
    required String waterId,
    required FishSide side,
    required String photoPath,
    double? weightKg,
    double? lengthCm,
    String? note,
  }) async {
    final c = Catch(
      id: _id('c'),
      fishId: fishId,
      anglerId: _current!.id,
      waterId: waterId,
      caughtAt: DateTime.now(),
      side: side,
      photoPath: photoPath,
      weightKg: weightKg,
      lengthCm: lengthCm,
      note: note,
    );
    _catches.add(c);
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
  }) async {
    final f = Fish(
      id: _id('f'),
      waterId: waterId,
      species: species,
      name: name,
      namedById: _current!.id,
    );
    _fish[f.id] = f;
    await addCatch(
      fishId: f.id,
      waterId: waterId,
      side: side,
      photoPath: photoPath,
      weightKg: weightKg,
      lengthCm: lengthCm,
      note: note,
    );
    return f;
  }
}
