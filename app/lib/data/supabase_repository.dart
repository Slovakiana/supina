import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../models.dart';
import 'photo_upload.dart';
import 'repository.dart';
import '../l10n.dart';

/// Ostrá implementácia nad Supabase (databáza, prihlásenie, fotky).
class SupabaseRepository extends SupinaRepository {
  SupabaseRepository(this._sb) {
    _authSub = _sb.auth.onAuthStateChange.listen((state) {
      if (state.event == AuthChangeEvent.signedOut) {
        // Aj keď relácia vyprší: ďalší rybár nesmie odoslať cudziu frontu.
        _current = null;
        clearCache();
        forgetPendingInMemory();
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

  @override
  Angler? get currentAngler => _current;

  String get _uid => _sb.auth.currentUser!.id;

  Future<void> _loadSession() async {
    await refresh();
    _current = anglerCache[_uid] ?? Angler(id: _uid, name: tr('Rybár'));
    notifyListeners();
    await loadPending(); // fronta tohto rybára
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
      if (f != null && f.existsSync()) await f.delete();
    } catch (e) {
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
    code: r['code'] as String?,
    carpMaxCm: (r['carp_max_cm'] as num?)?.toInt(),
    rulesNote: r['rules_note'] as String?,
    createdById: r['created_by'] as String?,
  );

  Fish _fish(Map<String, dynamic> r) => Fish(
    id: r['id'] as String,
    waterId: r['water_id'] as String,
    species: r['species'] as String,
    name: r['name'] as String,
    // Ak autor zmazal účet, ryba zostane bez neho.
    namedById: (r['named_by'] as String?) ?? '',
  );

  /// Tajné časti denníka, ktoré server ukázal (vlastné a zdieľané).
  final _journals = <String, Map<String, dynamic>>{};

  Catch _catch(Map<String, dynamic> r) {
    final j = _journals[r['id']];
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
      isPrivate: r['visibility'] == 'private',
      photoPath: path == null
          ? null
          : _sb.storage.from(photoBucket).getPublicUrl(path),
      note: r['note'] as String?,
      extras: CatchExtras.fromRow(
        r,
        journal: (j?['data'] as Map?)?.cast<String, dynamic>(),
        journalShared: j?['shared'] == true,
      ),
    );
  }

  bool _offline = false;

  @override
  bool get offline => _offline;

  /// Posledné dáta zo servera v telefóne (appka ukáže aj bez signálu).
  Future<File?> _snapshotFile() async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return null; // medzitým odhlásený
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/snapshot_$uid.json');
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
      await (await _snapshotFile())?.writeAsString(jsonEncode(r));
    } catch (e) {
      debugPrint('snapshot: $e');
    }
  }

  Future<List<List<Map<String, dynamic>>>?> _loadSnapshot() async {
    try {
      final f = await _snapshotFile();
      if (f == null || !f.existsSync()) return null;
      return [
        for (final t in jsonDecode(await f.readAsString()) as List)
          (t as List).cast<Map<String, dynamic>>(),
      ];
    } catch (e) {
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
      _sb.from('catch_like_counts').select(),
      _sb.from('catch_comment_counts').select(),
      _sb.from('blocks').select('blocked_id'),
      _sb
          .from('notifications')
          .select()
          .order('created_at', ascending: false)
          .limit(100),
      _sb.from('catch_journal').select('catch_id, shared, data'),
      // Len vlastné lajky (srdiečko); ostatné stačí spočítať.
      _sb
          .from('catch_likes')
          .select('catch_id')
          .eq('user_id', _sb.auth.currentUser?.id ?? ''),
    ]).timeout(const Duration(seconds: 20));
    return [for (final r in results) r.cast<Map<String, dynamic>>()];
  }

  /// Spracuje riadky; jeden neznámy alebo poškodený riadok (napr. nový
  /// druh upozornenia zo servera) nezhodí načítanie celej appky.
  static void _each(
    List<List<Map<String, dynamic>>> results,
    int i,
    void Function(Map<String, dynamic> r) f,
  ) {
    if (i >= results.length) return; // starší snapshot
    for (final r in results[i]) {
      try {
        f(r);
      } catch (e) {
        debugPrint('preskočený riadok ($i): $e');
      }
    }
  }

  void _apply(List<List<Map<String, dynamic>>> results) {
    clearCache();
    _each(results, 0, (r) {
      final a = _angler(r);
      anglerCache[a.id] = a;
    });
    _each(results, 1, (r) {
      final w = _water(r);
      waterCache[w.id] = w;
    });
    _each(results, 2, (r) {
      final f = _fish(r);
      fishCache[f.id] = f;
    });
    _journals.clear();
    _each(results, 8, (r) => _journals[r['catch_id'] as String] = r);
    _each(results, 3, (r) {
      final c = _catch(r);
      // Úlovok bez ryby alebo revíru (zmazané medzitým) neukazuj.
      final fish = fishCache[c.fishId];
      if (fish == null || !waterCache.containsKey(fish.waterId)) return;
      catchCache[c.id] = c;
    });
    _each(results, 4, (r) {
      likeCountCache[r['catch_id'] as String] = (r['likes'] as num).toInt();
    });
    _each(results, 5, (r) {
      commentCountCache[r['catch_id'] as String] = (r['comments'] as num)
          .toInt();
    });
    final uid = _sb.auth.currentUser?.id;
    _each(results, 9, (r) {
      if (uid == null) return;
      likeCache.putIfAbsent(r['catch_id'] as String, () => <String>{}).add(uid);
    });
    _each(results, 6, (r) => blockedCache.add(r['blocked_id'] as String));
    _each(results, 7, (r) {
      final kind = NotificationKind.values.asNameMap()[r['kind']];
      if (kind == null) return; // novší druh, ktorému appka nerozumie
      notificationCache.add(
        AppNotification(
          id: r['id'] as String,
          kind: kind,
          actorId: r['actor_id'] as String,
          catchId: r['catch_id'] as String,
          fishId: r['fish_id'] as String,
          createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
          read: r['read_at'] != null,
        ),
      );
    });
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

  @override
  Future<Water> updateWaterRules(Water w) async {
    final row = await _sb
        .from('waters')
        .update({
          'code': (w.code ?? '').trim().isEmpty ? null : w.code!.trim(),
          'carp_max_cm': w.carpMaxCm,
          'rules_note': (w.rulesNote ?? '').trim().isEmpty
              ? null
              : w.rulesNote!.trim(),
        })
        .eq('id', w.id)
        .select()
        .single();
    final saved = _water(row);
    waterCache[saved.id] = saved;
    notifyListeners();
    return saved;
  }

  /// Nahrá fotku do `<user_id>/<meno>.jpg` a vráti cestu.
  ///
  /// Fotka sa pred nahratím znova zakóduje bez metadát (GPS lovného
  /// miesta, model telefónu). [name] = ID úlovku: opakované nahratie
  /// po výpadku siete nevytvorí druhú kópiu.
  Future<String> _uploadPhoto(
    String localPath, {
    String bucket = photoBucket,
    String? name,
  }) async {
    final path = '$_uid/${name ?? newId()}.jpg';
    final bytes = await cleanPhoto(localPath);
    try {
      await _sb.storage
          .from(bucket)
          .uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          );
    } on StorageException catch (e) {
      // Už nahratá pri predošlom pokuse: v poriadku.
      final dup = e.statusCode == '409' || e.message.contains('exists');
      if (!dup) rethrow;
    }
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
    String? catchId,
    bool isPrivate = false,
  }) async {
    final id = catchId ?? newId();
    final storagePath = await _uploadPhoto(photoPath, name: id);
    Map<String, dynamic> row;
    try {
      row = await _sb
          .from('catches')
          .insert({
            'id': id,
            'fish_id': fishId,
            'side': side == FishSide.left ? 'left' : 'right',
            'weight_kg': weightKg,
            'length_cm': lengthCm,
            'photo_path': storagePath,
            'note': note,
            'caught_at': ?caughtAt?.toUtc().toIso8601String(),
            'visibility': isPrivate ? 'private' : 'public',
            ...extras.toRow(),
          })
          .select()
          .single();
    } on PostgrestException catch (e) {
      // Úlovok s týmto ID už je na serveri (odpoveď sa predtým stratila).
      if (e.code != '23505') rethrow;
      row = await _sb.from('catches').select().eq('id', id).single();
    }
    await _saveJournal(id, extras);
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
    String? catchId,
    bool isPrivate = false,
  }) async {
    final id = catchId ?? newId();
    final storagePath = await _uploadPhoto(photoPath, name: id);
    // Ryba aj prvý úlovok naraz; pri opakovaní vráti tú istú rybu.
    final row = await _sb.rpc<Map<String, dynamic>>(
      'create_fish_with_catch',
      params: {
        'p_catch_id': id,
        'p_water_id': waterId,
        'p_species': species,
        'p_name': name,
        'p_side': side == FishSide.left ? 'left' : 'right',
        'p_photo_path': storagePath,
        'p_weight_kg': weightKg,
        'p_length_cm': lengthCm,
        'p_note': note,
        'p_caught_at': caughtAt?.toUtc().toIso8601String(),
        'p_extras': extras.toRpc(),
        'p_visibility': isPrivate ? 'private' : 'public',
      },
    );
    final f = _fish(row);
    fishCache[f.id] = f;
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
    final before = likeCount(catchId);
    final liked = likes.contains(_uid);
    void set(bool on) {
      on ? likes.add(_uid) : likes.remove(_uid);
      likeCountCache[catchId] = on == liked
          ? before
          : (before + (on ? 1 : -1)).clamp(0, 1 << 30);
      notifyListeners();
    }

    set(!liked);
    try {
      if (liked) {
        await _sb
            .from('catch_likes')
            .delete()
            .eq('catch_id', catchId)
            .eq('user_id', _uid);
      } else {
        await _sb.from('catch_likes').insert({'catch_id': catchId});
      }
    } catch (_) {
      set(liked); // vrátiť späť
      rethrow;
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
    bool? isPrivate,
  }) async {
    final row = await _sb
        .from('catches')
        .update({
          'weight_kg': weightKg,
          'length_cm': lengthCm,
          'note': note,
          'visibility': ?switch (isPrivate) {
            true => 'private',
            false => 'public',
            null => null,
          },
          ...extras.toRow(),
        })
        .eq('id', catchId)
        .select()
        .single();
    await _saveJournal(catchId, extras);
    final c = _catch(row);
    catchCache[c.id] = c;
    notifyListeners();
  }

  /// Uloží tajnú časť denníka (alebo ju zmaže, keď je prázdna).
  Future<void> _saveJournal(String catchId, CatchExtras extras) async {
    final data = extras.journalData();
    if (data.isEmpty) {
      if (_journals.remove(catchId) != null) {
        await _sb.from('catch_journal').delete().eq('catch_id', catchId);
      }
      return;
    }
    final row = {
      'catch_id': catchId,
      'shared': extras.journalShared,
      'data': data,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    await _sb.from('catch_journal').upsert(row);
    _journals[catchId] = row;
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
    MatchResult manual(String problem) => MatchResult(
      candidates: manualCandidates(waterId, species),
      brainSaidNew: false,
      model: 'offline',
      problem: problem,
    );
    if (brainUrl.isEmpty) {
      return manual(tr('Mozog Šupiny je nedostupný, skontroluj pripojenie.'));
    }
    try {
      final base = Uri.parse(brainUrl);
      if (base.scheme != 'https' ||
          base.host.isEmpty ||
          base.userInfo.isNotEmpty ||
          base.hasQuery ||
          base.hasFragment) {
        return manual(tr('Mozog Šupiny je nedostupný, skontroluj pripojenie.'));
      }
      final root = brainUrl.replaceFirst(RegExp(r'/+$'), '');
      final probe = http.Request('GET', Uri.parse('$root/v2/capabilities'))
        ..followRedirects = false;
      final client = http.Client();
      try {
        final caps = await client
            .send(probe)
            .then(http.Response.fromStream)
            .timeout(const Duration(seconds: 15));
        if (caps.statusCode != 200) {
          return manual(
            tr('Mozog Šupiny je nedostupný, skontroluj pripojenie.'),
          );
        }
        final capabilities = jsonDecode(caps.body) as Map;
        if (capabilities['identification_enabled'] != true ||
            capabilities['api_version'] != 2 ||
            capabilities['automatic_identity_write'] != false ||
            capabilities['decision_policy'] != 'manual_review_only' ||
            _sb.auth.currentSession == null) {
          return manual(
            tr('Mozog Šupiny je nedostupný, skontroluj pripojenie.'),
          );
        }
        final bytes = await cleanPhoto(photoPath);
        if (bytes.length > 15 * 1024 * 1024) {
          return manual(
            tr('Mozog Šupiny je nedostupný, skontroluj pripojenie.'),
          );
        }
        final req =
            http.MultipartRequest('POST', Uri.parse('$root/v2/identify'))
              ..followRedirects = false
              ..headers.addAll(_brainAuth)
              ..fields['water_id'] = waterId
              ..fields['species'] = species
              ..fields['side'] = side.name
              ..files.add(
                http.MultipartFile.fromBytes(
                  'photo',
                  bytes,
                  filename: 'fish.jpg',
                ),
              );
        final res = await client
            .send(req)
            .then(http.Response.fromStream)
            .timeout(const Duration(seconds: 120));
        if (res.statusCode == 422) {
          return manual(
            tr(
              'Na fotke som nenašiel rybu. Vyber rybu ručne alebo odfoť '
              'celý bok ryby v rámčeku.',
            ),
          );
        }
        if (res.statusCode != 200) {
          return manual(
            trf('Mozog Šupiny teraz neodpovedá ({0}).', [res.statusCode]),
          );
        }
        final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
        if (body['api_version'] != 2 ||
            body['automatic_identity_write'] != false) {
          return manual(
            tr('Mozog Šupiny je nedostupný, skontroluj pripojenie.'),
          );
        }
        if (body['gallery_complete'] != true) {
          return manual(
            tr(
              'Mozog Šupiny neprehľadal všetky ryby revíru. Vyber rybu '
              'ručne alebo to skús neskôr.',
            ),
          );
        }
        if (body['status'] == 'insufficient_evidence') {
          return manual(
            tr(
              'Mozog Šupiny nenašiel rybu s rovnakým vzorom šupín. '
              'Porovnaj ryby ručne alebo pomenuj novú.',
            ),
          );
        }
        if (body['status'] != 'manual_review') {
          return manual(
            tr('Mozog Šupiny je nedostupný, skontroluj pripojenie.'),
          );
        }
        final candidates = <MatchCandidate>[];
        for (final c in (body['candidates'] as List).cast<Map>()) {
          final fish = fishCache[c['fish_id'] as String];
          if (fish == null) continue;
          candidates.add(
            MatchCandidate(
              fish: fish,
              score: 0,
              points: c['geometric_score'] as int?,
              catchId: c['catch_id'] as String?,
            ),
          );
        }
        if (candidates.isEmpty) {
          return manual(
            tr(
              'Mozog Šupiny nenašiel rybu s rovnakým vzorom šupín. '
              'Porovnaj ryby ručne alebo pomenuj novú.',
            ),
          );
        }
        return MatchResult(
          candidates: candidates,
          brainSaidNew: false,
          model: body['model'] as String,
          tookMs: body['took_ms'] as int?,
        );
      } finally {
        client.close();
      }
    } catch (_) {
      return manual(tr('Mozog Šupiny je nedostupný, skontroluj pripojenie.'));
    }
  }

  /// Povie mozgu, nech si predpočíta odtlačok nového úlovku.
  /// Len cez HTTPS; chyba nevadí, odtlačok sa spočíta pri hľadaní.
  void _enroll(String catchId) {
    final base = Uri.tryParse(brainUrl);
    if (base == null || base.scheme != 'https' || base.host.isEmpty) return;
    if (_sb.auth.currentSession == null) return;
    final root = brainUrl.replaceFirst(RegExp(r'/+$'), '');
    unawaited(
      http
          .post(
            Uri.parse('$root/enroll'),
            headers: {..._brainAuth, 'Content-Type': 'application/json'},
            body: jsonEncode({'catch_id': catchId}),
          )
          .timeout(const Duration(seconds: 60))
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
    if (result.isDemo || result.model == 'offline') return;
    try {
      await _sb.from('match_feedback').insert({
        'catch_id': catchId,
        'model': result.model,
        'suggested': [
          for (final c in result.candidates)
            {'fish_id': c.fish.id, 'score': c.points, 'confidence': null},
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
