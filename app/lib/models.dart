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
  const Angler({required this.id, required this.name});
  final String id;
  final String name;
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
    required this.waterId,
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
  final String waterId;
  final DateTime caughtAt;
  final FishSide side;
  final double? weightKg;
  final double? lengthCm;

  /// Lokálna cesta k fotke (neskôr URL v úložisku R2).
  final String? photoPath;
  final String? note;
}

/// Kandidát zhody vrátený rozpoznávaním.
class MatchCandidate {
  const MatchCandidate({required this.fish, required this.score});
  final Fish fish;

  /// Podobnosť 0–1.
  final double score;
}
