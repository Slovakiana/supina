/// Dátové modely aplikácie Šupina.
library;

enum WaterType { private, union }

extension WaterTypeLabel on WaterType {
  String get label => switch (this) {
    WaterType.private => 'Súkromný revír',
    WaterType.union => 'Zväzová voda',
  };
}

/// Ktorý bok ryby je na fotke. Šupiny na ľavom a pravom boku sa líšia,
/// preto sa porovnávajú len fotky toho istého boku.
enum FishSide { left, right }

extension FishSideLabel on FishSide {
  String get label => switch (this) {
    FishSide.left => 'Ľavý bok',
    FishSide.right => 'Pravý bok',
  };
}

const fishSpecies = <String>[
  'Kapor lysec',
  'Kapor šupináč',
  'Kapor hladký',
  'Amur',
  'Jeseter',
  'Sumec',
];

class Angler {
  const Angler({required this.id, required this.name, this.avatarUrl});
  final String id;
  final String name;

  /// URL profilovej fotky (alebo lokálna cesta v demo režime).
  final String? avatarUrl;
}

class Water {
  const Water({
    required this.id,
    required this.name,
    required this.type,
    required this.location,
  });
  final String id;
  final String name;
  final WaterType type;
  final String location;
}

/// Konkrétny jedinec ryby, ktorý appka rozpoznáva podľa šupín.
class Fish {
  Fish({
    required this.id,
    required this.waterId,
    required this.species,
    required this.name,
    required this.namedById,
  });
  final String id;
  final String waterId;
  final String species;
  final String name;

  /// Rybár, ktorý rybu chytil ako prvý a pomenoval ju.
  final String namedById;
}

class Catch {
  Catch({
    required this.id,
    required this.fishId,
    required this.anglerId,
    required this.caughtAt,
    required this.side,
    this.weightKg,
    this.lengthCm,
    this.photoPath,
    this.note,
  });
  final String id;
  final String fishId;
  final String anglerId;
  final DateTime caughtAt;
  final FishSide side;
  final double? weightKg;
  final double? lengthCm;

  /// Lokálna cesta k fotke alebo jej URL na serveri.
  final String? photoPath;
  final String? note;
}

class Comment {
  const Comment({
    required this.id,
    required this.catchId,
    required this.authorId,
    required this.body,
    required this.createdAt,
  });
  final String id;
  final String catchId;
  final String authorId;
  final String body;
  final DateTime createdAt;
}

/// Kandidát zhody vrátený rozpoznávaním.
class MatchCandidate {
  const MatchCandidate({
    required this.fish,
    required this.score,
    this.points,
    this.catchId,
  });
  final Fish fish;

  /// Istota zhody 0–1.
  final double score;

  /// Počet geometricky overených bodov šupín (mozog), `null` v deme.
  final int? points;

  /// Úlovok, s ktorého fotkou sa zhodla najlepšie.
  final String? catchId;
}

/// Výsledok rozpoznania z mozgu Šupiny.
class MatchResult {
  const MatchResult({
    required this.candidates,
    required this.brainSaidNew,
    required this.model,
    this.tookMs,
    this.problem,
  });

  /// Kandidáti od najistejšieho. Pri [brainSaidNew] sú to len najbližšie
  /// ryby, ktoré prah nepresiahli.
  final List<MatchCandidate> candidates;

  /// Mozog si myslí, že je to nová ryba.
  final bool brainSaidNew;

  /// Verzia mozgu (`supina-brain-0.2.0`, `demo`, `offline`).
  final String model;
  final int? tookMs;

  /// Ak sa rozpoznanie nepodarilo (bez signálu, ryba nenájdená), text
  /// pre rybára; kandidáti sú potom všetky ryby revíru na ručný výber.
  final String? problem;

  bool get isDemo => model == 'demo';
}
