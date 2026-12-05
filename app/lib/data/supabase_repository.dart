import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models.dart';
import 'repository.dart';

/// Ostrá implementácia nad Supabase (databáza, prihlásenie, fotky).
class SupabaseRepository extends SupinaRepository {
  SupabaseRepository(this._sb) {
    _authSub = _sb.auth.onAuthStateChange.listen((state) {
      if (state.event == AuthChangeEvent.signedOut) {
        _current = null;
        clearCache();
        notifyListeners();
      }
    });
    if (_sb.auth.currentUser != null) unawaited(_loadSession());
  }

  static const photoBucket = 'catch-photos';

  final SupabaseClient _sb;
  late final StreamSubscription<AuthState> _authSub;
  Angler? _current;
  final _rnd = Random.secure();

  @override
  Angler? get currentAngler => _current;

  String get _uid => _sb.auth.currentUser!.id;

  Future<void> _loadSession() async {
    await refresh();
    _current = anglerCache[_uid] ?? Angler(id: _uid, name: 'Rybár');
    notifyListeners();
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    await _sb.auth.signInWithPassword(email: email, password: password);
    await _loadSession();
  }

  @override
  Future<bool> signUp({
    required String email,
    required String password,
    required String name,
  }) async {
    final res = await _sb.auth.signUp(
      email: email,
      password: password,
      data: {'display_name': name},
    );
    if (res.session == null) return false; // treba potvrdiť e-mail
    await _loadSession();
    return true;
  }

  @override
  Future<void> signOut() => _sb.auth.signOut();

  // ---------- mapovanie riadkov ----------
  Angler _angler(Map<String, dynamic> r) =>
      Angler(id: r['id'] as String, name: r['display_name'] as String);

  Water _water(Map<String, dynamic> r) => Water(
    id: r['id'] as String,
    name: r['name'] as String,
    type: r['type'] == 'private' ? WaterType.private : WaterType.union,
    location: (r['location'] as String?) ?? '',
  );

  Fish _fish(Map<String, dynamic> r) => Fish(
    id: r['id'] as String,
    waterId: r['water_id'] as String,
    species: r['species'] as String,
    name: r['name'] as String,
    namedById: r['named_by'] as String,
  );

  Catch _catch(Map<String, dynamic> r) {
    final path = r['photo_path'] as String?;
    return Catch(
      id: r['id'] as String,
      fishId: r['fish_id'] as String,
      anglerId: r['angler_id'] as String,
      caughtAt: DateTime.parse(r['caught_at'] as String).toLocal(),
      side: r['side'] == 'left' ? FishSide.left : FishSide.right,
      weightKg: (r['weight_kg'] as num?)?.toDouble(),
      lengthCm: (r['length_cm'] as num?)?.toDouble(),
      photoPath: path == null
          ? null
          : _sb.storage.from(photoBucket).getPublicUrl(path),
      note: r['note'] as String?,
    );
  }

  @override
  Future<void> refresh() async {
    final results = await Future.wait([
      _sb.from('profiles').select(),
      _sb.from('waters').select(),
      _sb.from('fish').select(),
      _sb
          .from('catches')
          .select()
          .order('caught_at', ascending: false)
          .limit(1000),
    ]);
    clearCache();
    for (final r in results[0]) {
      final a = _angler(r);
      anglerCache[a.id] = a;
    }
    for (final r in results[1]) {
      final w = _water(r);
      waterCache[w.id] = w;
    }
    for (final r in results[2]) {
      final f = _fish(r);
      fishCache[f.id] = f;
    }
    for (final r in results[3]) {
      final c = _catch(r);
      catchCache[c.id] = c;
    }
    notifyListeners();
  }

  @override
  Future<Water> addWater({
    required String name,
    required WaterType type,
    String? location,
  }) async {
    final row = await _sb
        .from('waters')
        .insert({
          'name': name,
          'type': type == WaterType.private ? 'private' : 'union',
          'location': location,
        })
        .select()
        .single();
    final w = _water(row);
    waterCache[w.id] = w;
    notifyListeners();
    return w;
  }

  /// Nahrá fotku do `<user_id>/<náhodné meno>.<prípona>` a vráti cestu.
  Future<String> _uploadPhoto(String localPath) async {
    final ext = localPath.contains('.')
        ? localPath.split('.').last.toLowerCase()
        : 'jpg';
    final rand = List.generate(
      8,
      (_) => _rnd.nextInt(256),
    ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final path = '$_uid/${DateTime.now().millisecondsSinceEpoch}_$rand.$ext';
    await _sb.storage
        .from(photoBucket)
        .upload(
          path,
          File(localPath),
          fileOptions: FileOptions(
            contentType: switch (ext) {
              'png' => 'image/png',
              'heic' => 'image/heic',
              'webp' => 'image/webp',
              _ => 'image/jpeg',
            },
          ),
        );
    return path;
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
    final storagePath = await _uploadPhoto(photoPath);
    final row = await _sb
        .from('catches')
        .insert({
          'fish_id': fishId,
          'side': side == FishSide.left ? 'left' : 'right',
          'weight_kg': weightKg,
          'length_cm': lengthCm,
          'photo_path': storagePath,
          'note': note,
        })
        .select()
        .single();
    final c = _catch(row);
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
    final storagePath = await _uploadPhoto(photoPath);
    // Ryba aj prvý úlovok sa zapíšu naraz (funkcia add_new_fish v databáze).
    final row = await _sb.rpc<Map<String, dynamic>>(
      'add_new_fish',
      params: {
        'p_water_id': waterId,
        'p_species': species,
        'p_name': name,
        'p_side': side == FishSide.left ? 'left' : 'right',
        'p_photo_path': storagePath,
        'p_weight_kg': weightKg,
        'p_length_cm': lengthCm,
        'p_note': note,
      },
    );
    final f = _fish(row);
    fishCache[f.id] = f;
    await refresh(); // načíta aj nový úlovok
    return f;
  }

  @override
  void dispose() {
    _authSub.cancel();
    super.dispose();
  }
}
