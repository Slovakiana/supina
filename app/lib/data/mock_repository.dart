import '../models.dart';
import 'repository.dart';

/// Ukážkové dáta v pamäti; používajú ich testy a režim bez servera.
class MockRepository extends SupinaRepository {
  MockRepository() {
    _seed();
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
      ),
      Water(
        id: 'w2',
        name: 'Štrkovisko Číčov',
        type: WaterType.union,
        location: 'Číčov',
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
    ]) {
      catchCache[c.id] = c;
    }
  }

  @override
  Angler? get currentAngler => _current;

  void _signInAs(String name) {
    final existing = anglerCache.values.where((a) => a.name == name);
    if (existing.isNotEmpty) {
      _current = existing.first;
    } else {
      final id = _id('a');
      _current = anglerCache[id] = Angler(id: id, name: name);
    }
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
  }) async {
    final c = Catch(
      id: _id('c'),
      fishId: fishId,
      anglerId: _current!.id,
      caughtAt: DateTime.now(),
      side: side,
      photoPath: photoPath,
      weightKg: weightKg,
      lengthCm: lengthCm,
      note: note,
    );
    catchCache[c.id] = c;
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
    fishCache[f.id] = f;
    await addCatch(
      fishId: f.id,
      side: side,
      photoPath: photoPath,
      weightKg: weightKg,
      lengthCm: lengthCm,
      note: note,
    );
    return f;
  }
}
