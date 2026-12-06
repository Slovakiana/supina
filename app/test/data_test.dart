import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:supina/data/mock_repository.dart';
import 'package:supina/data/offline_queue.dart';
import 'package:supina/data/photo_upload.dart';
import 'package:supina/data/weather.dart';
import 'package:supina/models.dart';
import 'package:supina/data/stats.dart';
import 'package:supina/share/export_csv.dart';
import 'package:supina/widgets/journal.dart';

void main() {
  test('súkromný úlovok vidí len autor', () async {
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    final fish = repo.fishById('f1');
    final c = await repo.addCatch(
      fishId: fish.id,
      side: FishSide.left,
      photoPath: '/tmp/x.jpg',
      isPrivate: true,
    );
    expect(repo.feed.map((x) => x.id), contains(c.id));
    // Jozef pomenoval Matildu, ale súkromný úlovok nevidí ani o ňom nevie.
    await repo.signIn(email: 'jozef@example.com', password: 'x');
    expect(repo.feed.map((x) => x.id), isNot(contains(c.id)));
    expect(repo.catchesOfFish(fish.id).map((x) => x.id), isNot(contains(c.id)));
    expect(repo.notifications.where((n) => n.catchId == c.id), isEmpty);
  });

  test('opakované odoslanie s rovnakým ID nevytvorí duplikát', () async {
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    final id = newId();
    final f1 = await repo.addNewFish(
      name: 'Dvojička',
      species: 'Kapor lysec',
      waterId: 'w1',
      side: FishSide.left,
      photoPath: '/tmp/x.jpg',
      catchId: id,
    );
    final f2 = await repo.addNewFish(
      name: 'Dvojička',
      species: 'Kapor lysec',
      waterId: 'w1',
      side: FishSide.left,
      photoPath: '/tmp/x.jpg',
      catchId: id,
    );
    expect(f2.id, f1.id);
    expect(
      repo.fishInWater('w1').where((f) => f.name == 'Dvojička'),
      hasLength(1),
    );
    expect(repo.catchesOfFish(f1.id), hasLength(1));
  });

  test('ID úlovku je UUID v4', () {
    final ids = {for (var i = 0; i < 200; i++) newId()};
    expect(ids, hasLength(200));
    for (final id in ids) {
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(id),
        isTrue,
        reason: id,
      );
    }
  });

  test('fotka na nahratie nemá GPS ani iné metadáta', () async {
    final photo = img.Image(width: 3000, height: 1500);
    img.fill(photo, color: img.ColorRgb8(200, 150, 60));
    photo.exif.gpsIfd['GPSLatitude'] = img.IfdValueRational(48, 1);
    photo.exif.imageIfd['Model'] = img.IfdValueAscii('Telefón');
    final dir = Directory.systemTemp.createTempSync('supina');
    final path = '${dir.path}/ulovok.jpg';
    File(path).writeAsBytesSync(img.encodeJpg(photo));
    expect(
      img.decodeJpgExif(File(path).readAsBytesSync())!.gpsIfd.isEmpty,
      isFalse,
    );

    final clean = await cleanPhoto(path);
    final out = img.decodeJpg(clean)!;
    expect(out.width, 2400); // zmenšená
    final exif = img.decodeJpgExif(clean);
    expect(
      exif == null || (exif.gpsIfd.isEmpty && exif.imageIfd.isEmpty),
      isTrue,
    );
    dir.deleteSync(recursive: true);
  });

  test('čakajúci úlovok si pamätá súkromie a ID', () {
    final p = PendingCatch(
      id: newId(),
      caughtAt: DateTime(2026, 6, 1),
      photoPath: '/tmp/x.jpg',
      waterId: 'w1',
      species: 'Amur',
      side: FishSide.right,
      newFishName: 'Zelenáč',
      isPrivate: true,
    );
    final back = PendingCatch.fromJson(p.toJson());
    expect(back.id, p.id);
    expect(back.isPrivate, isTrue);
    expect(back.newFishName, 'Zelenáč');
  });

  test('neznáma chyba nie je výpadok siete', () {
    expect(isNetworkError(const SocketException('x')), isTrue);
    expect(isNetworkError(StateError('kontrola zlyhala')), isFalse);
  });

  test('počasie sa doplní pri odoslaní úlovku bez signálu', () async {
    final repo = MockRepository()..pendingStore = MemoryPendingStore();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    DateTime? asked;
    repo.weatherAt = (place, when) async {
      asked = when;
      expect(place.lat, 48.15);
      return const Weather(tempC: 12, pressureHpa: 1018, moonPhase: 0.5);
    };
    final caught = DateTime.now().subtract(const Duration(hours: 5));
    await repo.enqueue(
      PendingCatch(
        id: newId(),
        caughtAt: caught,
        photoPath: '/tmp/x.jpg',
        waterId: 'w1',
        species: 'Kapor lysec',
        side: FishSide.left,
        fishId: 'f1',
        place: Place.coarse(48.1489, 17.1077),
        extras: const CatchExtras(
          released: true,
          details: {'out_of_water_s': 75, 'treated': true},
        ),
      ),
    );
    expect(await repo.syncPending(), 1);
    expect(asked, caught);
    final c = repo.catchesOfFish('f1').first;
    expect(c.extras.weather?.pressureHpa, 1018);
    expect(c.extras.outOfWaterS, 75);
    expect(c.extras.treated, isTrue);
    repo.dispose();
  });

  test('miesto a starostlivosť prežijú uloženie fronty', () {
    final p = PendingCatch(
      id: 'a',
      caughtAt: DateTime(2026, 6, 1),
      photoPath: '/tmp/x.jpg',
      waterId: 'w1',
      species: 'Amur',
      side: FishSide.left,
      fishId: 'f1',
      place: const Place(48.15, 17.11),
      extras: const CatchExtras(details: {'injury': 'natrhnutá pera'}),
    );
    final back = PendingCatch.fromJson(p.toJson());
    expect(back.place?.lon, 17.11);
    expect(back.extras.injury, 'natrhnutá pera');
  });

  test('počasie z hodinových údajov: najbližšia hodina a trend tlaku', () {
    final j = {
      'hourly': {
        'time': [
          for (var h = 0; h < 6; h++) '2026-06-01T${'$h'.padLeft(2, '0')}:00',
        ],
        'temperature_2m': [10, 11, 12, 13, 14, 15],
        'pressure_msl': [1010, 1011, 1012, 1013, 1014, 1016],
        'wind_speed_10m': [5, 5, 5, 5, 5, 5],
      },
    };
    final w = WeatherService.parseHourly(j, DateTime.utc(2026, 6, 1, 4, 20))!;
    expect(w.tempC, 14);
    expect(w.pressureTrend, 3); // 1014 − 1011
    expect(WeatherService.parseHourly(j, DateTime.utc(2026, 6, 2, 12)), isNull);
  });

  test('stará fotka z galérie: dátum a miesto z EXIF', () async {
    final photo = img.Image(width: 64, height: 32);
    photo.exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii(
      '2025:06:14 05:42:10',
    );
    photo.exif.gpsIfd['GPSLatitudeRef'] = img.IfdValueAscii('N');
    photo.exif.gpsIfd['GPSLatitude'] = img.IfdValueRational.list([
      img.Rational(48, 1),
      img.Rational(9, 1),
      img.Rational(0, 1),
    ]);
    photo.exif.gpsIfd['GPSLongitudeRef'] = img.IfdValueAscii('E');
    photo.exif.gpsIfd['GPSLongitude'] = img.IfdValueRational.list([
      img.Rational(17, 1),
      img.Rational(6, 1),
      img.Rational(36, 1),
    ]);
    final dir = Directory.systemTemp.createTempSync('supina');
    final path = '${dir.path}/stara.jpg';
    File(path).writeAsBytesSync(img.encodeJpg(photo));
    final m = await readPhotoMeta(path);
    expect(m.takenAt, DateTime(2025, 6, 14, 5, 42, 10));
    expect(m.lat, closeTo(48.15, 0.001));
    expect(m.lon, closeTo(17.11, 0.001));
    dir.deleteSync(recursive: true);
  });

  test('fotka bez EXIF nič neprezradí', () async {
    final dir = Directory.systemTemp.createTempSync('supina');
    final path = '${dir.path}/nova.jpg';
    File(path).writeAsBytesSync(img.encodeJpg(img.Image(width: 8, height: 8)));
    final m = await readPhotoMeta(path);
    expect(m.takenAt, isNull);
    expect(m.lat, isNull);
    dir.deleteSync(recursive: true);
  });

  test('denník: tajná časť sa uloží vo fronte aj zo staršej verzie', () {
    const e = CatchExtras(
      bait: 'Boilie',
      rig: 'Chod',
      depthM: 2.5,
      released: true,
      details: {'treated': true},
      journal: {'spot': 'Prút 2', 'size_mm': 20},
      journalShared: true,
    );
    expect(e.toRow().containsKey('bait'), isFalse); // do stĺpcov úlovku nie
    expect(e.journalData(), {
      'spot': 'Prút 2',
      'size_mm': 20,
      'bait': 'Boilie',
      'rig': 'Chod',
      'depth_m': 2.5,
    });
    final back = CatchExtras.fromJson(e.toJson());
    expect(back.bait, 'Boilie');
    expect(back.depthM, 2.5);
    expect(back.spot, 'Prút 2');
    expect(back.sizeMm, 20);
    expect(back.journalShared, isTrue);
    expect(back.treated, isTrue);
    // Fronta zo staršej verzie mala nástrahu priamo v extras.
    final old = CatchExtras.fromJson({'bait': 'Kukurica', 'released': false});
    expect(old.bait, 'Kukurica');
    expect(old.released, isFalse);
  });

  test('cudzí nezdieľaný denník sa neukáže', () async {
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    final secret = await repo.addCatch(
      fishId: 'f1',
      side: FishSide.left,
      photoPath: '/tmp/x.jpg',
      extras: const CatchExtras(bait: 'Scopex', journal: {'spot': 'Prút 2'}),
    );
    final shared = await repo.addCatch(
      fishId: 'f1',
      side: FishSide.left,
      photoPath: '/tmp/y.jpg',
      extras: const CatchExtras(bait: 'Kukurica', journalShared: true),
    );
    expect(repo.extrasFor(secret).bait, 'Scopex'); // autor vidí
    await repo.signIn(email: 'jozef@example.com', password: 'x');
    expect(repo.extrasFor(repo.catchById(secret.id)!).bait, isNull);
    expect(repo.extrasFor(repo.catchById(secret.id)!).spot, isNull);
    expect(repo.extrasFor(repo.catchById(shared.id)!).bait, 'Kukurica');
  });

  test('váženie vo vaku a odhad', () {
    final j = JournalController();
    expect(j.netWeight(15.4), 15.4);
    j.sling.text = '0,9';
    expect(j.netWeight(15.4), 14.5);
    expect(j.value.slingKg, 0.9);
    j.estimated = true;
    final c = Catch(
      id: 'x',
      fishId: 'f',
      anglerId: 'a',
      caughtAt: DateTime(2026),
      side: FishSide.left,
      weightKg: 30,
      extras: j.value,
    );
    expect(c.weightLabel, '~30,0 kg');
    final real = Catch(
      id: 'y',
      fishId: 'f',
      anglerId: 'a',
      caughtAt: DateTime(2026),
      side: FishSide.left,
      weightKg: 12,
    );
    // Odhad (30 kg) nie je rekord, skutočné vyváženie (12 kg) áno.
    expect(heaviest([c, real])!.id, 'y');
    j.dispose();
  });

  test('návrhy: najprv vlastné, potom bežné', () {
    expect(
      learnedSuggestions(
        ['Scopex', 'Kukurica', 'scopex ', 'Scopex', null],
        ['Boilie', 'Kukurica'],
      ),
      ['Scopex', 'Kukurica', 'scopex', 'Boilie'],
    );
  });

  group('kontrola váhy a pravidiel', () {
    Catch at(String id, DateTime t, double? kg, {bool est = false}) => Catch(
      id: id,
      fishId: 'f',
      anglerId: 'a',
      caughtAt: t,
      side: FishSide.left,
      weightKg: kg,
      extras: CatchExtras(details: est ? {'weight_estimated': true} : {}),
    );
    final t0 = DateTime(2025, 5, 1);

    test('reálny rast prejde, skok o 8 kg za mesiac nie', () {
      final prev = [at('p', t0, 12)];
      expect(
        weightConflict(13.5, t0.add(const Duration(days: 30)), prev),
        isNull,
      );
      expect(
        weightConflict(15, t0.add(const Duration(days: 365)), prev),
        isNull,
      );
      expect(
        weightConflict(20, t0.add(const Duration(days: 30)), prev)?.id,
        'p',
      );
      // Odhad sa na porovnanie nepoužije.
      expect(weightConflict(20, t0, [at('e', t0, 12, est: true)]), isNull);
    });

    test('podozrivá váha sa nepočíta do rekordu ryby', () async {
      final repo = MockRepository();
      await repo.signIn(email: 'peter@example.com', password: 'x');
      final fish = repo.fishById('f1');
      final real = heaviest(repo.catchesOfFish(fish.id));
      final fake = await repo.addCatch(
        fishId: fish.id,
        side: FishSide.left,
        photoPath: '/tmp/x.jpg',
        weightKg: (real?.weightKg ?? 10) + 15,
      );
      expect(repo.weightSuspect(fake), isTrue);
      expect(repo.verified(fake), isFalse);
      expect(
        heaviest(repo.catchesOfFish(fish.id), skip: repo.weightSuspect)?.id,
        isNot(fake.id),
      );
    });

    test('pokoj pre rybu a nevidené sezóny', () {
      final now = DateTime(2026, 6, 10);
      expect(
        restWarning(now.subtract(const Duration(days: 3)), now),
        isNotNull,
      );
      expect(restWarning(now.subtract(const Duration(days: 30)), now), isNull);
      expect(restWarning(null, now), isNull);
      expect(unseenSeasons(DateTime(2024, 5, 1), now), 2);
      expect(unseenSeasons(DateTime(2026, 1, 1), now), 0);
    });

    test('horná lovná miera kapra', () {
      const w = Water(
        id: 'w',
        name: 'X',
        type: WaterType.union,
        location: '',
        carpMaxCm: 70,
      );
      expect(w.ruleWarning('Kapor lysec', 75), isNotNull);
      expect(w.ruleWarning('Kapor lysec', 65), isNull);
      expect(w.ruleWarning('Amur', 90), isNull);
      expect(w.ruleWarning('Kapor lysec', null), isNull);
    });
  });

  test('sumár úlovkov ako CSV', () async {
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    final me = repo.currentAngler!;
    final c = await repo.addCatch(
      fishId: 'f1',
      side: FishSide.left,
      photoPath: '/tmp/x.jpg',
      weightKg: 12.5,
      lengthCm: 68,
      extras: const CatchExtras(released: true),
    );
    final csv = seasonCsv(repo, me.id, c.caughtAt.year);
    final lines = csv.trim().split('\n');
    expect(lines.first, startsWith('Dátum;Čas;Číslo revíru'));
    expect(csv, contains('12,50;68;nie'));
    expect(seasonCsv(repo, me.id, 1990).trim().split('\n'), hasLength(1));
  });

  test('rozmazanie pozadia nechá stred ostrý', () {
    final image = img.Image(width: 160, height: 120);
    // Šachovnica: ostré hrany, ktoré rozmazanie zahladí.
    for (var y = 0; y < 120; y++) {
      for (var x = 0; x < 160; x++) {
        final on = (x ~/ 4 + y ~/ 4).isEven;
        image.setPixelRgb(x, y, on ? 255 : 0, on ? 255 : 0, on ? 255 : 0);
      }
    }
    final out = blurOutsideFish(image);
    // Stred je nezmenený.
    expect(out.getPixel(80, 60).r, image.getPixel(80, 60).r);
    expect(out.getPixel(81, 60).r, image.getPixel(81, 60).r);
    // Roh je rozmazaný do šeda.
    final corner = out.getPixel(2, 2).r;
    expect(corner, inInclusiveRange(40, 215));
    // Ostrú časť možno presunúť na rybu mimo stredu.
    final moved = blurOutsideFish(image, cx: 0.25, cy: 0.8, size: 0.6);
    expect(moved.getPixel(40, 96).r, image.getPixel(40, 96).r);
    expect(moved.getPixel(81, 60).r, isNot(image.getPixel(81, 60).r));
  });
}
