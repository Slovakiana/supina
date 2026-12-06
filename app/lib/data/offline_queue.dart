import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models.dart';
import 'weather.dart';

/// Úlovok uložený v telefóne, kým nie je signál.
class PendingCatch {
  const PendingCatch({
    required this.id,
    required this.caughtAt,
    required this.photoPath,
    required this.waterId,
    required this.species,
    required this.side,
    this.fishId,
    this.newFishName,
    this.weightKg,
    this.lengthCm,
    this.note,
    this.extras = const CatchExtras(),
    this.isPrivate = false,
    this.place,
    this.error,
  }) : assert((fishId == null) != (newFishName == null));

  final String id;
  final DateTime caughtAt;
  final String photoPath;
  final String waterId;
  final String species;
  final FishSide side;

  /// Známa ryba (úlovok k nej) alebo meno novej ryby.
  final String? fishId;
  final String? newFishName;
  final double? weightKg;
  final double? lengthCm;
  final String? note;
  final CatchExtras extras;
  final bool isPrivate;

  /// Približné miesto na dodatočné zistenie počasia. Neodosiela sa.
  final Place? place;

  /// Prečo sa úlovok nepodarilo odoslať (nie kvôli signálu).
  final String? error;

  bool get isNewFish => newFishName != null;

  PendingCatch copyWith({
    String? id,
    String? photoPath,
    String? error,
    CatchExtras? extras,
  }) => PendingCatch(
    id: id ?? this.id,
    caughtAt: caughtAt,
    photoPath: photoPath ?? this.photoPath,
    waterId: waterId,
    species: species,
    side: side,
    fishId: fishId,
    newFishName: newFishName,
    weightKg: weightKg,
    lengthCm: lengthCm,
    note: note,
    extras: extras ?? this.extras,
    isPrivate: isPrivate,
    place: place,
    error: error,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'caught_at': caughtAt.toIso8601String(),
    'photo_path': photoPath,
    'water_id': waterId,
    'species': species,
    'side': side.name,
    'fish_id': fishId,
    'new_fish_name': newFishName,
    'weight_kg': weightKg,
    'length_cm': lengthCm,
    'note': note,
    'extras': extras.toJson(),
    'private': isPrivate,
    if (place case final p?) 'place': [p.lat, p.lon],
    'error': error,
  };

  factory PendingCatch.fromJson(Map<String, dynamic> j) => PendingCatch(
    id: j['id'] as String,
    caughtAt: DateTime.parse(j['caught_at'] as String),
    photoPath: j['photo_path'] as String,
    waterId: j['water_id'] as String,
    species: j['species'] as String,
    side: FishSide.values.byName(j['side'] as String),
    fishId: j['fish_id'] as String?,
    newFishName: j['new_fish_name'] as String?,
    weightKg: (j['weight_kg'] as num?)?.toDouble(),
    lengthCm: (j['length_cm'] as num?)?.toDouble(),
    note: j['note'] as String?,
    extras: CatchExtras.fromJson(
      (j['extras'] as Map?)?.cast<String, dynamic>() ?? const {},
    ),
    isPrivate: j['private'] as bool? ?? false,
    place: switch (j['place']) {
      [final num lat, final num lon] => Place(lat.toDouble(), lon.toDouble()),
      _ => null,
    },
    error: j['error'] as String?,
  );
}

/// Kam sa ukladá fronta. V testoch stačí pamäť.
abstract class PendingStore {
  Future<List<PendingCatch>> load();
  Future<void> save(List<PendingCatch> items);

  /// Skopíruje fotku na trvalé miesto (dočasné súbory foťáka systém maže).
  Future<String> keepPhoto(String id, String path);
  Future<void> dropPhoto(String path);
}

class MemoryPendingStore implements PendingStore {
  List<PendingCatch> items = [];

  @override
  Future<List<PendingCatch>> load() async => [...items];

  @override
  Future<void> save(List<PendingCatch> items) async => this.items = [...items];

  @override
  Future<String> keepPhoto(String id, String path) async => path;

  @override
  Future<void> dropPhoto(String path) async {}
}

/// Fronta v priečinku appky: `pending/<rybár>/queue.json` a fotky vedľa.
/// Každý rybár má vlastnú frontu, takže po prihlásení iného rybára sa
/// cudzie úlovky neodošlú pod jeho menom.
class FilePendingStore implements PendingStore {
  FilePendingStore(this.userId);

  /// Prihlásený rybár (null = nikto, fronta je prázdna).
  final String? Function() userId;

  Future<Directory?> _userDir() async {
    final uid = userId();
    if (uid == null) return null;
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/pending/$uid');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  Future<Directory> _dir() async {
    final d = await _userDir();
    if (d == null) throw StateError('Nikto nie je prihlásený.');
    return d;
  }

  @override
  Future<List<PendingCatch>> load() async {
    final dir = await _userDir();
    if (dir == null) return [];
    final f = File('${dir.path}/queue.json');
    if (!f.existsSync()) return [];
    try {
      final list = jsonDecode(await f.readAsString()) as List;
      return [
        for (final j in list.cast<Map<String, dynamic>>())
          PendingCatch.fromJson(j),
      ];
    } on FormatException {
      return [];
    }
  }

  @override
  Future<void> save(List<PendingCatch> items) async {
    final dir = await _userDir();
    if (dir == null) return;
    final f = File('${dir.path}/queue.json');
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final i in items) i.toJson()]));
    await tmp.rename(f.path);
  }

  @override
  Future<String> keepPhoto(String id, String path) async {
    final dir = await _dir();
    if (path.startsWith(dir.path)) return path;
    final ext = path.contains('.') ? path.split('.').last : 'jpg';
    final dst = '${dir.path}/$id.$ext';
    await File(path).copy(dst);
    return dst;
  }

  @override
  Future<void> dropPhoto(String path) async {
    final dir = await _userDir();
    if (dir == null) return;
    final f = File(path);
    if (path.startsWith(dir.path) && f.existsSync()) await f.delete();
  }
}

/// Je chyba len výpadok siete (vtedy úlovok počká na signál)?
bool isNetworkError(Object e) {
  if (e is SocketException ||
      e is TimeoutException ||
      e is http.ClientException ||
      e is HandshakeException) {
    return true;
  }
  final s = e.toString();
  return const [
    'SocketException',
    'Failed host lookup',
    'Network is unreachable',
    'Connection refused',
    'Connection reset',
    'Connection closed',
    'ClientException',
    'TimeoutException',
  ].any(s.contains);
}
