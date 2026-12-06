/// Dátové modely aplikácie Šupina.
library;

import 'l10n.dart';

enum WaterType { private, union }

extension WaterTypeLabel on WaterType {
  String get label => switch (this) {
    WaterType.private => tr('Súkromný revír'),
    WaterType.union => tr('Zväzová voda'),
  };
}

/// Ktorý bok ryby je na fotke. Šupiny na ľavom a pravom boku sa líšia,
/// preto sa porovnávajú len fotky toho istého boku.
enum FishSide { left, right }

extension FishSideLabel on FishSide {
  String get label => switch (this) {
    FishSide.left => tr('Ľavý bok'),
    FishSide.right => tr('Pravý bok'),
  };
}

/// Druhy rýb. Ukladajú sa po slovensky (spoločné meno v databáze);
/// na obrazovke ich prekladá [speciesLabel].
const fishSpecies = <String>[
  'Kapor lysec',
  'Kapor šupináč',
  'Kapor hladký',
  'Sazan',
  'Koi',
  'Amur',
  'Jeseter',
  'Jeseter malý',
  'Jeseter sibírsky',
  'Jeseter ruský',
  'Vyza veľká',
  'Sumec',
  'Mrena',
  'Šťuka',
];

/// Kapor v akejkoľvek podobe (horná lovná miera platí pre všetky).
bool isCarp(String species) =>
    species.startsWith('Kapor') || species == 'Sazan';

/// Názov druhu v jazyku appky.
String speciesLabel(String species) => tr(species);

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
    this.code,
    this.carpMaxCm,
    this.rulesNote,
    this.createdById,
  });
  final String id;
  final String name;
  final WaterType type;
  final String location;

  /// Číslo revíru (napr. „2-1234-1-1“) pre sumár úlovkov.
  final String? code;

  /// Horná lovná miera kapra v cm: väčšieho kapra treba pustiť.
  final int? carpMaxCm;

  /// Ďalšie pravidlá revíru (krátka poznámka).
  final String? rulesNote;

  /// Kto revír založil (smie upraviť pravidlá).
  final String? createdById;

  bool get hasRules =>
      code != null || carpMaxCm != null || (rulesNote ?? '').isNotEmpty;

  Water copyWith({
    String? code,
    int? carpMaxCm,
    String? rulesNote,
    bool clearCarpMax = false,
  }) => Water(
    id: id,
    name: name,
    type: type,
    location: location,
    code: code ?? this.code,
    carpMaxCm: clearCarpMax ? null : (carpMaxCm ?? this.carpMaxCm),
    rulesNote: rulesNote ?? this.rulesNote,
    createdById: createdById,
  );

  /// Upozornenie, ak úlovok porušuje pravidlá revíru (inak `null`).
  String? ruleWarning(String species, double? lengthCm) {
    final max = carpMaxCm;
    if (max == null || lengthCm == null) return null;
    if (!isCarp(species)) return null;
    if (lengthCm <= max) return null;
    return trf(
      'Kapor nad hornou lovnou mierou revíru ({0} cm) – musí ísť späť do vody.',
      [max],
    );
  }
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
    this.extras = const CatchExtras(),
    this.isPrivate = false,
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
  final CatchExtras extras;

  /// Súkromný úlovok vidí len autor.
  final bool isPrivate;

  /// Váha na zobrazenie; odhad má vlnovku („~12,0 kg“).
  String? get weightLabel => weightKg == null
      ? null
      : '${extras.weightEstimated ? '~' : ''}${dec(weightKg!, 1)} kg';

  Catch copyWith({
    double? weightKg,
    double? lengthCm,
    String? note,
    CatchExtras? extras,
    bool? isPrivate,
    bool clearWeight = false,
    bool clearLength = false,
    bool clearNote = false,
  }) => Catch(
    id: id,
    fishId: fishId,
    anglerId: anglerId,
    caughtAt: caughtAt,
    side: side,
    weightKg: clearWeight ? null : (weightKg ?? this.weightKg),
    lengthCm: clearLength ? null : (lengthCm ?? this.lengthCm),
    photoPath: photoPath,
    note: clearNote ? null : (note ?? this.note),
    extras: extras ?? this.extras,
    isPrivate: isPrivate ?? this.isPrivate,
  );
}

/// Voliteľné údaje rybárskeho denníka k úlovku.
///
/// Verejné (stĺpce úlovku): pustená, počasie, [details] (starostlivosť,
/// váženie). Tajné (tabuľka catch_journal): nástraha, montáž, hĺbka a
/// [journal] (miesto, vzdialenosť, krmenie, dno…). Tie vidí len autor,
/// ostatní iba ak [journalShared].
class CatchExtras {
  const CatchExtras({
    this.bait,
    this.rig,
    this.depthM,
    this.released,
    this.weather,
    this.details = const {},
    this.journal = const {},
    this.journalShared = false,
  });

  /// Nástraha (boilie, kukurica, pelety…).
  final String? bait;

  /// Montáž (method feeder, chod, PVA…).
  final String? rig;
  final double? depthM;

  /// Ryba pustená späť do vody.
  final bool? released;
  final Weather? weather;

  /// Verejné ďalšie údaje (stĺpec `details`). Neznáme kľúče sa zachovajú.
  final Map<String, dynamic> details;

  /// Tajné ďalšie údaje denníka okrem nástrahy, montáže a hĺbky.
  final Map<String, dynamic> journal;

  /// Rybár ukazuje nástrahu a miesto aj ostatným.
  final bool journalShared;

  /// Koľko sekúnd bola ryba mimo vody.
  int? get outOfWaterS => (details['out_of_water_s'] as num?)?.toInt();

  /// Rany ošetrené dezinfekciou.
  bool? get treated => details['treated'] as bool?;

  /// Poznámka o zranení (staré rany, poškodené pery…).
  String? get injury => details['injury'] as String?;

  /// Hmotnosť vážiaceho vaku, ktorá sa odpočítala (kg).
  double? get slingKg => (details['sling_kg'] as num?)?.toDouble();

  /// Váha je odhad (bez váhy); nepočíta sa do rekordov.
  bool get weightEstimated => details['weight_estimated'] == true;

  /// Prút alebo miesto (napr. „Prút 2, pri ostrovčeku“).
  String? get spot => journal['spot'] as String?;

  /// Vzdialenosť nástrahy od brehu (m).
  double? get distanceM => (journal['distance_m'] as num?)?.toDouble();

  /// Krmenie (čo a koľko).
  String? get baiting => journal['baiting'] as String?;

  /// Dno: bahno, štrk, piesok, tráva, kamene…
  String? get bottom => journal['bottom'] as String?;

  /// Príchuť boilies.
  String? get flavor => journal['flavor'] as String?;

  /// Priemer boilies (mm).
  int? get sizeMm => (journal['size_mm'] as num?)?.toInt();

  bool get isEmpty =>
      released == null && weather == null && details.isEmpty && !hasJournal;

  bool get hasJournal =>
      bait != null || rig != null || depthM != null || journal.isNotEmpty;

  CatchExtras copyWith({Weather? weather, Map<String, dynamic>? details}) =>
      CatchExtras(
        bait: bait,
        rig: rig,
        depthM: depthM,
        released: released,
        weather: weather ?? this.weather,
        details: details ?? this.details,
        journal: journal,
        journalShared: journalShared,
      );

  /// Bez tajnej časti (cudzí úlovok, ktorý autor nezdieľa).
  CatchExtras get public =>
      CatchExtras(released: released, weather: weather, details: details);

  /// Verejné stĺpce úlovku.
  Map<String, dynamic> toRow() => {
    'released': released,
    'weather': weather?.toJson(),
    'details': details,
  };

  /// Tajná časť denníka (stĺpec `data` v catch_journal).
  Map<String, dynamic> journalData() => {
    ...journal,
    'bait': ?bait,
    'rig': ?rig,
    'depth_m': ?depthM,
  };

  /// Parametre pre create_fish_with_catch.
  Map<String, dynamic> toRpc() => {
    ...toRow(),
    'journal': journalData(),
    'journal_shared': journalShared,
  };

  /// Uloženie v telefóne (fronta bez signálu).
  Map<String, dynamic> toJson() => toRpc();

  factory CatchExtras.fromJson(Map<String, dynamic> j) => CatchExtras.fromRow(
    j,
    journal:
        (j['journal'] as Map?)?.cast<String, dynamic>() ??
        // staršia fronta: nástraha priamo v extras
        {'bait': ?j['bait'], 'rig': ?j['rig'], 'depth_m': ?j['depth_m']},
    journalShared: j['journal_shared'] == true,
  );

  /// [r] = riadok úlovku, [journal] = `data` z catch_journal (ak je).
  factory CatchExtras.fromRow(
    Map<String, dynamic> r, {
    Map<String, dynamic>? journal,
    bool journalShared = false,
  }) {
    final j = {...?journal};
    return CatchExtras(
      bait: j.remove('bait') as String?,
      rig: j.remove('rig') as String?,
      depthM: (j.remove('depth_m') as num?)?.toDouble(),
      released: r['released'] as bool?,
      weather: r['weather'] is Map
          ? Weather.fromJson((r['weather'] as Map).cast<String, dynamic>())
          : null,
      details: r['details'] is Map
          ? (r['details'] as Map).cast<String, dynamic>()
          : const {},
      journal: j,
      journalShared: journalShared,
    );
  }
}

/// Počasie v čase úlovku (Open-Meteo). Poloha sa neukladá.
class Weather {
  const Weather({
    required this.tempC,
    required this.pressureHpa,
    this.pressureTrend,
    this.windKmh,
    this.windDirDeg,
    this.cloudPct,
    required this.moonPhase,
  });

  final double tempC;
  final double pressureHpa;

  /// Zmena tlaku za posledné 3 hodiny (hPa); kaprári to sledujú.
  final double? pressureTrend;
  final double? windKmh;
  final double? windDirDeg;
  final double? cloudPct;

  /// Fáza mesiaca 0–1 (0 = nov, 0,5 = spln).
  final double moonPhase;

  Map<String, dynamic> toJson() => {
    'temp_c': tempC,
    'pressure_hpa': pressureHpa,
    'pressure_trend': pressureTrend,
    'wind_kmh': windKmh,
    'wind_dir_deg': windDirDeg,
    'cloud_pct': cloudPct,
    'moon_phase': moonPhase,
  };

  factory Weather.fromJson(Map<String, dynamic> j) {
    double? d(String k) => (j[k] as num?)?.toDouble();
    return Weather(
      tempC: d('temp_c') ?? 0,
      pressureHpa: d('pressure_hpa') ?? 0,
      pressureTrend: d('pressure_trend'),
      windKmh: d('wind_kmh'),
      windDirDeg: d('wind_dir_deg'),
      cloudPct: d('cloud_pct'),
      moonPhase: d('moon_phase') ?? 0,
    );
  }

  String get moonLabel => switch (moonPhase) {
    < 0.03 || >= 0.97 => tr('Nov'),
    < 0.22 => tr('Dorastá'),
    < 0.28 => tr('Prvá štvrť'),
    < 0.47 => tr('Dorastá'),
    < 0.53 => tr('Spln'),
    < 0.72 => tr('Cúva'),
    < 0.78 => tr('Posledná štvrť'),
    _ => tr('Cúva'),
  };

  String get pressureTrendLabel => switch (pressureTrend) {
    null => '',
    < -1 => tr('klesá'),
    > 1 => tr('stúpa'),
    _ => tr('stály'),
  };

  String get windDirLabel {
    if (windDirDeg == null) return '';
    const dirs = ['S', 'SV', 'V', 'JV', 'J', 'JZ', 'Z', 'SZ'];
    return dirs[((windDirDeg! % 360) / 45).round() % 8];
  }
}

/// Fáza mesiaca 0–1 pre dátum (synodický mesiac od známeho novu).
double moonPhaseOf(DateTime t) {
  const synodic = 29.530588853;
  final ref = DateTime.utc(2000, 1, 6, 18, 14);
  final days = t.toUtc().difference(ref).inSeconds / 86400;
  final p = (days / synodic) % 1;
  return p < 0 ? p + 1 : p;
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

enum NotificationKind { recatch, comment, like }

/// Upozornenie pre rybára: niekto chytil jeho rybu, komentár, lajk.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.actorId,
    required this.catchId,
    required this.fishId,
    required this.createdAt,
    this.read = false,
  });
  final String id;
  final NotificationKind kind;
  final String actorId;
  final String catchId;
  final String fishId;
  final DateTime createdAt;
  final bool read;

  AppNotification markRead() => AppNotification(
    id: id,
    kind: kind,
    actorId: actorId,
    catchId: catchId,
    fishId: fishId,
    createdAt: createdAt,
    read: true,
  );
}

/// Desatinné číslo po slovensky (čiarka): dec(15.8, 1) == '15,8'.
String dec(double v, int digits) =>
    v.toStringAsFixed(digits).replaceAll('.', ',');
