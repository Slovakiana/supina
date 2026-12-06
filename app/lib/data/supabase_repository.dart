import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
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
  static const avatarBucket = 'avatars';

  /// Úlovok → cesta fotky v úložisku (na zmazanie fotky so úlovkom).
  final _photoKeys = <String, String>{};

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
  Future<void> signOut() async {
    await _forgetLocal();
    await _sb.auth.signOut();
  }

  /// Zmaže z telefónu uložené dáta a čakajúce úlovky tohto rybára.
  Future<void> _forgetLocal() async {
    try {
      final f = await _snapshotFile();
      if (f.existsSync()) await f.delete();
    } on Exception catch (e) {
      debugPrint('snapshot: $e');
    }
    await clearPending();
  }

  // ---------- mapovanie riadkov ----------
  Angler _angler(Map<String, dynamic> r) {
    final avatar = r['avatar_path'] as String?;
    return Angler(
      id: r['id'] as String,
      name: r['display_name'] as String,
      avatarUrl: avatar == null
          ? null
          : _sb.storage.from(avatarBucket).getPublicUrl(avatar),
    );
  }

  Comment _comment(Map<String, dynamic> r) => Comment(
    id: r['id'] as String,
    catchId: r['catch_id'] as String,
    authorId: r['author_id'] as String,
    body: r['body'] as String,
    createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
  );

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
    // Ak autor zmazal účet, ryba zostane bez neho.
    namedById: (r['named_by'] as String?) ?? '',
  );

  Catch _catch(Map<String, dynamic> r) {
    final path = r['photo_path'] as String?;
    if (path != null) _photoKeys[r['id'] as String] = path;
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
      extras: CatchExtras.fromRow(r),
    );
  }

  bool _offline = false;

  @override
  bool get offline => _offline;

  /// Posledné dáta zo servera v telefóne (appka ukáže aj bez signálu).
  Future<File> _snapshotFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/snapshot_$_uid.json');
  }

  @override
  Future<void> refresh() async {
    List<List<Map<String, dynamic>>> results;
    try {
      results = await _fetchAll();
      _offline = false;
      unawaited(_saveSnapshot(results));
    } catch (e) {
      if (!isOfflineError(e)) rethrow;
      _offline = true;
      final saved = await _loadSnapshot();
      if (saved == null || catchCache.isNotEmpty) {
        notifyListeners();
        return;
      }
      results = saved;
    }
    _apply(results);
    if (!_offline && pending.isNotEmpty) unawaited(syncPending());
  }

  Future<void> _saveSnapshot(List<List<Map<String, dynamic>>> r) async {
    try {
      await (await _snapshotFile()).writeAsString(jsonEncode(r));
    } on Exception catch (e) {
      debugPrint('snapshot: $e');
    }
  }

  Future<List<List<Map<String, dynamic>>>?> _loadSnapshot() async {
    try {
      final f = await _snapshotFile();
      if (!f.existsSync()) return null;
      return [
        for (final t in jsonDecode(await f.readAsString()) as List)
          (t as List).cast<Map<String, dynamic>>(),
      ];
    } on Exception catch (e) {
      debugPrint('snapshot: $e');
      return null;
    }
  }

  Future<List<List<Map<String, dynamic>>>> _fetchAll() async {
    final results = await Future.wait([
      _sb.from('profiles').select(),
      _sb.from('waters').select(),
      _sb.from('fish').select(),
      _sb
          .from('catches')
          .select()
          .order('caught_at', ascending: false)
          .limit(1000),
      _sb.from('catch_likes').select('catch_id, user_id'),
      _sb.from('catch_comments').select('catch_id'),
      _sb.from('blocks').select('blocked_id'),
      _sb
          .from('notifications')
          .select()
          .order('created_at', ascending: false)
          .limit(100),
    ]).timeout(const Duration(seconds: 20));
    return [for (final r in results) r.cast<Map<String, dynamic>>()];
  }

  void _apply(List<List<Map<String, dynamic>>> results) {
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
    for (final r in results[4]) {
      likeCache
          .putIfAbsent(r['catch_id'] as String, () => <String>{})
          .add(r['user_id'] as String);
    }
    for (final r in results[5]) {
      final id = r['catch_id'] as String;
      commentCountCache[id] = commentCount(id) + 1;
    }
    for (final r in results[6]) {
      blockedCache.add(r['blocked_id'] as String);
    }
    // Starší snapshot nemusí mať upozornenia.
    for (final r in results.length > 7 ? results[7] : const []) {
      notificationCache.add(
        AppNotification(
          id: r['id'] as String,
          kind: NotificationKind.values.byName(r['kind'] as String),
          actorId: r['actor_id'] as String,
          catchId: r['catch_id'] as String,
          fishId: r['fish_id'] as String,
          createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
          read: r['read_at'] != null,
        ),
      );
    }
    final me = anglerCache[_sb.auth.currentUser?.id];
    if (me != null) _current = me;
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
  Future<String> _uploadPhoto(
    String localPath, {
    String bucket = photoBucket,
  }) async {
    final ext = localPath.contains('.')
        ? localPath.split('.').last.toLowerCase()
        : 'jpg';
    final rand = List.generate(
      8,
      (_) => _rnd.nextInt(256),
    ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final path = '$_uid/${DateTime.now().millisecondsSinceEpoch}_$rand.$ext';
    await _sb.storage
        .from(bucket)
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
    CatchExtras extras = const CatchExtras(),
    DateTime? caughtAt,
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
          'caught_at': ?caughtAt?.toUtc().toIso8601String(),
          ...extras.toRow(),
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
    CatchExtras extras = const CatchExtras(),
    DateTime? caughtAt,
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
    if (!extras.isEmpty || caughtAt != null) {
      await _sb
          .from('catches')
          .update({
            ...extras.toRow(),
            'caught_at': ?caughtAt?.toUtc().toIso8601String(),
          })
          .eq('fish_id', f.id)
          .eq('angler_id', _uid);
    }
    await refresh(); // načíta aj nový úlovok
    return f;
  }

  @override
  Future<void> deleteCatch(String catchId) async {
    await _sb.from('catches').delete().eq('id', catchId);
    final key = _photoKeys.remove(catchId);
    if (key != null) {
      try {
        await _sb.storage.from(photoBucket).remove([key]);
      } catch (_) {
        // Fotka navyše v úložisku neprekáža; úlovok je už zmazaný.
      }
    }
    removeCatchFromCache(catchId);
    notifyListeners();
  }

  @override
  Future<void> toggleLike(String catchId) async {
    final likes = likeCache.putIfAbsent(catchId, () => <String>{});
    if (likes.contains(_uid)) {
      likes.remove(_uid);
      notifyListeners();
      try {
        await _sb
            .from('catch_likes')
            .delete()
            .eq('catch_id', catchId)
            .eq('user_id', _uid);
      } catch (_) {
        likes.add(_uid);
        notifyListeners();
        rethrow;
      }
    } else {
      likes.add(_uid);
      notifyListeners();
      try {
        await _sb.from('catch_likes').insert({'catch_id': catchId});
      } catch (_) {
        likes.remove(_uid);
        notifyListeners();
        rethrow;
      }
    }
  }

  @override
  Future<List<Comment>> loadComments(String catchId) async {
    final rows = await _sb
        .from('catch_comments')
        .select()
        .eq('catch_id', catchId)
        .order('created_at');
    final list = rows.map(_comment).toList();
    commentCountCache[catchId] = list.length;
    return list.where((c) => !isBlocked(c.authorId)).toList();
  }

  @override
  Future<Comment> addComment(String catchId, String body) async {
    final row = await _sb
        .from('catch_comments')
        .insert({'catch_id': catchId, 'body': body})
        .select()
        .single();
    commentCountCache[catchId] = commentCount(catchId) + 1;
    notifyListeners();
    return _comment(row);
  }

  @override
  Future<void> deleteComment(Comment comment) async {
    await _sb.from('catch_comments').delete().eq('id', comment.id);
    commentCountCache[comment.catchId] = commentCount(comment.catchId) - 1;
    notifyListeners();
  }

  @override
  Future<void> updateProfile({String? name, String? avatarLocalPath}) async {
    final update = <String, dynamic>{};
    if (name != null) update['display_name'] = name;
    if (avatarLocalPath != null) {
      update['avatar_path'] = await _uploadPhoto(
        avatarLocalPath,
        bucket: avatarBucket,
      );
    }
    if (update.isEmpty) return;
    final row = await _sb
        .from('profiles')
        .update(update)
        .eq('id', _uid)
        .select()
        .single();
    _current = anglerCache[_uid] = _angler(row);
    notifyListeners();
  }

  @override
  void dispose() {
    _authSub.cancel();
    super.dispose();
  }

  @override
  Future<void> markNotificationsRead() async {
    if (unreadNotifications == 0) return;
    await super.markNotificationsRead();
    try {
      await _sb
          .from('notifications')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('user_id', _uid)
          .isFilter('read_at', null);
    } on Exception catch (e) {
      debugPrint('upozornenia: $e');
    }
  }

  // ---------- denník, bezpečnosť, účet ----------

  @override
  Future<void> updateCatch(
    String catchId, {
    double? weightKg,
    double? lengthCm,
    String? note,
    required CatchExtras extras,
  }) async {
    final row = await _sb
        .from('catches')
        .update({
          'weight_kg': weightKg,
          'length_cm': lengthCm,
          'note': note,
          ...extras.toRow(),
        })
        .eq('id', catchId)
        .select()
        .single();
    final c = _catch(row);
    catchCache[c.id] = c;
    notifyListeners();
  }

  @override
  Future<void> renameFish(String fishId, String name) async {
    final row = await _sb
        .from('fish')
        .update({'name': name})
        .eq('id', fishId)
        .select()
        .single();
    final f = _fish(row);
    fishCache[f.id] = f;
    notifyListeners();
  }

  @override
  Future<void> report({
    String? catchId,
    String? commentId,
    String? anglerId,
    required String reason,
  }) => _sb.from('reports').insert({
    'catch_id': catchId,
    'comment_id': commentId,
    'reported_user_id': anglerId,
    'reason': reason,
  });

  @override
  Future<void> setBlocked(String anglerId, bool blocked) async {
    if (blocked) {
      await _sb.from('blocks').upsert({'blocked_id': anglerId});
      blockedCache.add(anglerId);
    } else {
      await _sb
          .from('blocks')
          .delete()
          .eq('blocker_id', _uid)
          .eq('blocked_id', anglerId);
      blockedCache.remove(anglerId);
    }
    notifyListeners();
  }

  @override
  Future<void> deleteAccount() async {
    // Najprv fotky (úložisko), potom účet a dáta (funkcia v databáze).
    for (final bucket in [photoBucket, avatarBucket]) {
      try {
        final files = await _sb.storage
            .from(bucket)
            .list(path: _uid, searchOptions: const SearchOptions(limit: 1000));
        if (files.isNotEmpty) {
          await _sb.storage.from(bucket).remove([
            for (final f in files) '$_uid/${f.name}',
          ]);
        }
      } on Exception catch (e) {
        debugPrint('zmazanie fotiek ($bucket): $e');
      }
    }
    await _sb.rpc<void>('delete_my_account');
    await _forgetLocal();
    await _sb.auth.signOut();
  }

  // ---------- mozog Šupiny ----------

  Map<String, String> get _brainAuth => {
    'Authorization': 'Bearer ${_sb.auth.currentSession?.accessToken ?? ''}',
  };

  @override
  Future<MatchResult> findMatches({
    required String photoPath,
    required String waterId,
    required String species,
    required FishSide side,
  }) async {
    if (brainUrl.isEmpty) {
      return super.findMatches(
        photoPath: photoPath,
        waterId: waterId,
        species: species,
        side: side,
      );
    }
    MatchResult manual(String problem) => MatchResult(
      candidates: manualCandidates(waterId, species),
      brainSaidNew: false,
      model: 'offline',
      problem: problem,
    );
    try {
      final req = http.MultipartRequest('POST', Uri.parse('$brainUrl/identify'))
        ..headers.addAll(_brainAuth)
        ..fields['water_id'] = waterId
        ..fields['species'] = species
        ..fields['side'] = side.name
        ..files.add(await http.MultipartFile.fromPath('photo', photoPath));
      final res = await http.Response.fromStream(
        await req.send().timeout(const Duration(seconds: 60)),
      );
      if (res.statusCode == 422) {
        return manual(
          'Na fotke som nenašiel rybu. Vyber rybu ručne alebo odfoť '
          'celý bok ryby v rámčeku.',
        );
      }
      if (res.statusCode != 200) {
        return manual('Mozog Šupiny teraz neodpovedá (${res.statusCode}).');
      }
      final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
      final candidates = <MatchCandidate>[];
      for (final c in (body['candidates'] as List).cast<Map>()) {
        final fish = fishCache[c['fish_id'] as String];
        if (fish == null) continue;
        candidates.add(
          MatchCandidate(
            fish: fish,
            score: (c['confidence'] as num).toDouble(),
            points: c['score'] as int?,
            catchId: c['catch_id'] as String?,
          ),
        );
      }
      return MatchResult(
        candidates: candidates,
        brainSaidNew: body['is_new'] as bool,
        model: body['model'] as String,
        tookMs: body['took_ms'] as int?,
      );
    } on Exception catch (e) {
      debugPrint('mozog: $e');
      return manual('Mozog Šupiny je nedostupný, skontroluj pripojenie.');
    }
  }

  /// Povie mozgu, nech si predpočíta odtlačok nového úlovku.
  void _enroll(String catchId) {
    if (brainUrl.isEmpty) return;
    unawaited(
      http
          .post(
            Uri.parse('$brainUrl/enroll'),
            headers: {..._brainAuth, 'Content-Type': 'application/json'},
            body: jsonEncode({'catch_id': catchId}),
          )
          .then<void>((_) {}, onError: (Object e) => debugPrint('enroll: $e')),
    );
  }

  @override
  Future<void> recordMatchFeedback({
    required MatchResult result,
    required String? catchId,
    required String? chosenFishId,
    required bool choseNew,
  }) async {
    if (result.isDemo) return;
    try {
      await _sb.from('match_feedback').insert({
        'catch_id': catchId,
        'model': result.model,
        'suggested': [
          for (final c in result.candidates)
            {'fish_id': c.fish.id, 'score': c.points, 'confidence': c.score},
        ],
        'brain_said_new': result.brainSaidNew,
        'chosen_fish_id': chosenFishId,
        'chose_new': choseNew,
        'took_ms': result.tookMs,
      });
      if (catchId != null) _enroll(catchId);
    } on Exception catch (e) {
      debugPrint('feedback: $e');
    }
  }
}
