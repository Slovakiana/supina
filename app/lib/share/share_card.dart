import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app_scope.dart';
import '../art/scale_art.dart';
import '../data/stats.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/catch_tile.dart';
import '../widgets/fish_shape.dart';
import '../l10n.dart';

/// Spoločné kreslenie kariet na zdieľanie (text, logo, štítok).
mixin _CardKit {
  Rect _cover(Size src, Size dst) {
    final s = dst.width / dst.height;
    if (src.width / src.height > s) {
      final cw = src.height * s;
      return Rect.fromLTWH((src.width - cw) / 2, 0, cw, src.height);
    }
    final ch = src.width / s;
    return Rect.fromLTWH(0, (src.height - ch) * 0.4, src.width, ch);
  }

  void _fishLogo(Canvas canvas, Offset at, double width) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(width, width / fishFrameAspect);
    canvas.drawPath(unitFishPath(), Paint()..color = Brand.amber);
    canvas.restore();
  }

  void _pill(Canvas canvas, String text, Offset at, double u) {
    final tp = _layout(text, 30 * u, FontWeight.w800, Colors.black, 3 * u);
    final r = RRect.fromRectAndRadius(
      Rect.fromLTWH(at.dx, at.dy, tp.width + 44 * u, tp.height + 20 * u),
      Radius.circular(40 * u),
    );
    canvas.drawRRect(r, Paint()..color = Brand.amber);
    tp.paint(canvas, at + Offset(22 * u, 10 * u));
  }

  TextPainter _layout(
    String text,
    double size,
    FontWeight weight,
    Color color,
    double spacing, [
    double? maxWidth,
  ]) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: 'Roboto',
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: spacing,
        height: 1.1,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 2,
    ellipsis: '…',
  )..layout(maxWidth: maxWidth ?? double.infinity);

  /// Nakreslí text a vráti jeho výšku.
  double _text(
    Canvas canvas,
    String text,
    Offset at, {
    required double size,
    FontWeight weight = FontWeight.w400,
    Color color = Colors.white,
    double spacing = 0,
    double? maxWidth,
  }) {
    final tp = _layout(text, size, weight, color, spacing, maxWidth);
    tp.paint(canvas, at);
    return tp.height;
  }
}

/// Formát príbehu (Instagram, WhatsApp, Facebook): 1080 × 1920.
const shareWidth = 1080.0;
const shareHeight = 1920.0;

/// Hashtagy kaprárskej komunity (aby príspevok našli aj cudzí rybári).
const shareHashtags = '#supina #kaprarina #carpfishing';

/// Údaje na kartu úlovku.
class ShareCardData {
  const ShareCardData({
    required this.fishName,
    required this.species,
    required this.anglerName,
    required this.waterName,
    required this.caughtAt,
    required this.timesCaught,
    this.weightKg,
    this.lengthCm,
    this.returned = false,
  });

  /// „Matilda sa vrátila“: moju rybu chytil niekto iný.
  final bool returned;
  final String fishName;
  final String species;
  final String anglerName;
  final String waterName;
  final DateTime caughtAt;
  final int timesCaught;
  final double? weightKg;
  final double? lengthCm;

  factory ShareCardData.of(
    BuildContext context,
    Catch c, {
    bool returned = false,
  }) {
    final repo = AppScope.of(context);
    final fish = repo.fishById(c.fishId);
    final catches = repo.catchesOfFish(fish.id);
    return ShareCardData(
      fishName: fish.name,
      species: fish.species,
      anglerName: repo.anglerById(c.anglerId).name,
      waterName: repo.waterById(fish.waterId).name,
      caughtAt: c.caughtAt,
      timesCaught: catches.where((x) => !x.caughtAt.isAfter(c.caughtAt)).length,
      weightKg: c.weightKg,
      lengthCm: c.lengthCm,
      returned: returned,
    );
  }

  /// Text k obrázku pri zdieľaní.
  String get message => switch ((returned, timesCaught)) {
    (true, _) => trf(
      '{0} sa vrátila! Tentoraz ju chytil {1} ({2}), '
      'už po {3}. raz. Spoznala ju appka Šupina. {4}',
      [fishName, anglerName, waterName, timesCaught, shareHashtags],
    ),
    (false, > 1) => trf(
      'Chytil som {0} ({1}), už po {2}. raz! '
      'Spoznala ju appka Šupina. {3}',
      [fishName, waterName, timesCaught, shareHashtags],
    ),
    _ => trf('Chytil som novú rybu a pomenoval som ju {0}! {1}', [
      fishName,
      shareHashtags,
    ]),
  };
}

/// Karta úlovku na zdieľanie: fotka, meno ryby, miery a kto ju chytil.
class ShareCardPainter extends CustomPainter with _CardKit {
  ShareCardPainter({required this.data, this.photo});
  final ShareCardData data;
  final ui.Image? photo;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / shareWidth;
    final w = size.width, h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0B1F1B),
    );

    // Fotka cez hornú časť s prechodom do tmavej.
    final photoRect = Rect.fromLTWH(0, 0, w, h * 0.66);
    final p = photo;
    if (p != null) {
      final src = _cover(
        Size(p.width.toDouble(), p.height.toDouble()),
        photoRect.size,
      );
      canvas.drawImageRect(
        p,
        src,
        photoRect,
        Paint()..filterQuality = FilterQuality.high,
      );
    } else {
      canvas.drawRect(photoRect, Paint()..color = Brand.lake);
    }
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.40, w, h * 0.27),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h * 0.40),
          Offset(0, h * 0.67),
          [const Color(0x000B1F1B), const Color(0xFF0B1F1B)],
        ),
    );
    // Horný pásik so značkou.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, 150 * u),
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, 150 * u), [
          const Color(0x99000000),
          const Color(0x00000000),
        ]),
    );
    _fishLogo(canvas, Offset(60 * u, 52 * u), 70 * u);
    _text(
      canvas,
      'ŠUPINA',
      Offset(146 * u, 52 * u),
      size: 40 * u,
      weight: FontWeight.w900,
      spacing: 6 * u,
    );

    var y = h * 0.62;
    if (data.returned) {
      _pill(canvas, tr('SA VRÁTILA!'), Offset(70 * u, y), u);
      y += 90 * u;
    } else if (data.timesCaught > 1) {
      _pill(
        canvas,
        trf('CHYTENÁ {0}×', [data.timesCaught]),
        Offset(70 * u, y),
        u,
      );
      y += 90 * u;
    } else {
      _pill(canvas, tr('NOVÁ RYBA'), Offset(70 * u, y), u);
      y += 90 * u;
    }
    y += _text(
      canvas,
      data.fishName.toUpperCase(),
      Offset(70 * u, y),
      size: data.fishName.length > 12 ? 104 * u : 136 * u,
      weight: FontWeight.w900,
      maxWidth: w - 140 * u,
    );
    y += 8 * u;
    y += _text(
      canvas,
      '${speciesLabel(data.species)} · ${data.waterName}',
      Offset(70 * u, y),
      size: 40 * u,
      color: const Color(0xCCFFFFFF),
      maxWidth: w - 140 * u,
    );
    y += 56 * u;

    String n(double v, int d) => v.toStringAsFixed(d).replaceAll('.', ',');
    final stats = <(String, String)>[
      if (data.weightKg != null) (tr('VÁHA'), '${n(data.weightKg!, 1)} kg'),
      if (data.lengthCm != null) (tr('DĹŽKA'), '${n(data.lengthCm!, 0)} cm'),
      (tr('DÁTUM'), DateFormat('d. M. yyyy', dateLocale).format(data.caughtAt)),
    ];
    final colW = (w - 140 * u) / stats.length;
    for (final (i, (label, value)) in stats.indexed) {
      final x = 70 * u + i * colW;
      _text(
        canvas,
        label,
        Offset(x, y),
        size: 28 * u,
        color: Brand.amber,
        weight: FontWeight.w700,
        spacing: 3 * u,
      );
      _text(
        canvas,
        value,
        Offset(x, y + 42 * u),
        size: 52 * u,
        weight: FontWeight.w800,
        maxWidth: colW - 12 * u,
      );
    }
    y += 160 * u;
    _text(
      canvas,
      data.returned
          ? trf('Tentoraz ju chytil {0} · {1}. raz', [
              data.anglerName,
              data.timesCaught,
            ])
          : trf('Chytil {0}', [data.anglerName]),
      Offset(70 * u, y),
      size: 40 * u,
      color: const Color(0xCCFFFFFF),
      maxWidth: w - 140 * u,
    );

    // Pätička: výzva pre ostatných.
    final fy = h - 150 * u;
    canvas.drawLine(
      Offset(70 * u, fy - 30 * u),
      Offset(w - 70 * u, fy - 30 * u),
      Paint()
        ..color = const Color(0x33FFFFFF)
        ..strokeWidth = 2 * u,
    );
    _text(
      canvas,
      tr('Chytil si ju aj ty? Šupina ju spozná podľa šupín.'),
      Offset(70 * u, fy),
      size: 34 * u,
      color: const Color(0xB3FFFFFF),
      maxWidth: w - 140 * u,
    );
  }

  @override
  bool shouldRepaint(ShareCardPainter old) =>
      old.photo != photo || old.data != data;
}

Future<Uint8List> renderShareCard(ShareCardData data, ui.Image? photo) async {
  final rec = ui.PictureRecorder();
  ShareCardPainter(
    data: data,
    photo: photo,
  ).paint(Canvas(rec), const Size(shareWidth, shareHeight));
  final img = await rec.endRecording().toImage(
    shareWidth.toInt(),
    shareHeight.toInt(),
  );
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return bytes!.buffer.asUint8List();
}

/// Vytvorí kartu úlovku a otvorí zdieľanie (Instagram, WhatsApp…).
Future<void> shareCatch(
  BuildContext context,
  Catch c, {
  bool returned = false,
}) async {
  final data = ShareCardData.of(context, c, returned: returned);
  final messenger = ScaffoldMessenger.of(context);
  final box = context.findRenderObject() as RenderBox?;
  try {
    final photo = c.photoPath == null
        ? null
        : await resolveImage(imageProvider(c.photoPath!));
    final png = await renderShareCard(data, photo);
    photo?.dispose();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/supina-ulovok-${c.id}.png');
    await file.writeAsBytes(png);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        text: data.message,
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(trf('Úlovok sa nepodarilo zdieľať: {0}', [e]))),
    );
  }
}

/// Pozvánka pre kamaráta (text s odkazom na appku).
Future<void> shareInvite(BuildContext context, {Fish? fish, Water? water}) {
  final box = context.findRenderObject() as RenderBox?;
  final text = switch ((fish, water)) {
    (final f?, _) => trf(
      'Chytil som {0} – si na rade! Pridaj sa do Šupiny a uvidíš, '
      'kto ju ešte chytil: {1}',
      [f.name, inviteUrl],
    ),
    (_, final w?) => trf(
      'Rybárime na {0}. Pridaj sa do Šupiny, nech vieme, ktoré '
      'ryby tu plávajú: {1}',
      [w.name, inviteUrl],
    ),
    _ => trf(
      'Skús Šupinu – appku, ktorá spozná konkrétnu rybu podľa šupín a '
      'ukáže, kto ju už chytil: {0}',
      [inviteUrl],
    ),
  };
  return SharePlus.instance.share(
    ShareParams(
      text: text,
      sharePositionOrigin: box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size,
    ),
  );
}

/// Kam pozvánka vedie. Kým appka nie je v obchodoch, na stránku vydaní.
const inviteUrl = String.fromEnvironment(
  'INVITE_URL',
  defaultValue: 'https://github.com/Slovakiana/supina/releases',
);

/// Súhrn sezóny na zdieľanie (koniec roka, „moja sezóna 2026“).
class SeasonCardPainter extends CustomPainter with _CardKit {
  SeasonCardPainter({
    required this.stats,
    required this.angler,
    this.photo,
    this.bestFish,
  });
  final SeasonStats stats;
  final String angler;
  final ui.Image? photo;

  /// Meno ryby s rekordom sezóny.
  final String? bestFish;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / shareWidth;
    final w = size.width, h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0B1F1B),
    );
    final photoRect = Rect.fromLTWH(0, 0, w, h * 0.45);
    final p = photo;
    if (p != null) {
      canvas.drawImageRect(
        p,
        _cover(Size(p.width.toDouble(), p.height.toDouble()), photoRect.size),
        photoRect,
        Paint()..filterQuality = FilterQuality.high,
      );
    } else {
      canvas.drawRect(photoRect, Paint()..color = Brand.lake);
    }
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.25, w, h * 0.21),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, h * 0.25),
          Offset(0, h * 0.46),
          [const Color(0x000B1F1B), const Color(0xFF0B1F1B)],
        ),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, 150 * u),
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, 150 * u), [
          const Color(0x99000000),
          const Color(0x00000000),
        ]),
    );
    _fishLogo(canvas, Offset(60 * u, 52 * u), 70 * u);
    _text(
      canvas,
      'ŠUPINA',
      Offset(146 * u, 52 * u),
      size: 40 * u,
      weight: FontWeight.w900,
      spacing: 6 * u,
    );

    final m = 70 * u;
    var y = h * 0.40;
    _pill(canvas, trf('MOJA SEZÓNA {0}', [stats.year]), Offset(m, y), u);
    y += 100 * u;
    y += _text(
      canvas,
      angler,
      Offset(m, y),
      size: 96 * u,
      weight: FontWeight.w900,
      maxWidth: w - 2 * m,
    );
    y += 50 * u;

    String n(double v, int d) => v.toStringAsFixed(d).replaceAll('.', ',');
    final cells = <(String, String)>[
      (tr('ÚLOVKOV'), '${stats.catches.length}'),
      (tr('RÔZNYCH RÝB'), '${stats.distinctFish}'),
      (tr('POMENOVANÝCH'), '${stats.namedFish}'),
      (tr('KG SPOLU'), n(stats.totalKg, 0)),
    ];
    final colW = (w - 2 * m) / 2;
    for (final (i, (label, value)) in cells.indexed) {
      final x = m + (i % 2) * colW;
      final cy = y + (i ~/ 2) * 190 * u;
      _text(
        canvas,
        value,
        Offset(x, cy),
        size: 100 * u,
        weight: FontWeight.w900,
        maxWidth: colW - 12 * u,
      );
      _text(
        canvas,
        label,
        Offset(x, cy + 118 * u),
        size: 28 * u,
        color: Brand.amber,
        weight: FontWeight.w700,
        spacing: 3 * u,
      );
    }
    y += 400 * u;
    final best = stats.seasonBest;
    if (best?.weightKg case final kg?) {
      _text(
        canvas,
        tr('REKORD SEZÓNY'),
        Offset(m, y),
        size: 28 * u,
        color: Brand.amber,
        weight: FontWeight.w700,
        spacing: 3 * u,
      );
      y += 44 * u;
      _text(
        canvas,
        '${bestFish ?? 'Ryba'} · ${n(kg, 1)} kg',
        Offset(m, y),
        size: 56 * u,
        weight: FontWeight.w800,
        maxWidth: w - 2 * m,
      );
    }

    final fy = h - 150 * u;
    canvas.drawLine(
      Offset(m, fy - 30 * u),
      Offset(w - m, fy - 30 * u),
      Paint()
        ..color = const Color(0x33FFFFFF)
        ..strokeWidth = 2 * u,
    );
    _text(
      canvas,
      tr('Každá ryba má svoje meno. Šupina ju spozná podľa šupín.'),
      Offset(m, fy),
      size: 34 * u,
      color: const Color(0xB3FFFFFF),
      maxWidth: w - 2 * m,
    );
  }

  @override
  bool shouldRepaint(SeasonCardPainter old) =>
      old.stats != stats || old.photo != photo;
}

/// Vytvorí obrázok sezóny a otvorí zdieľanie.
Future<void> shareSeason(BuildContext context, SeasonStats stats) async {
  final repo = AppScope.of(context);
  final me = repo.currentAngler;
  if (me == null) return;
  final messenger = ScaffoldMessenger.of(context);
  final box = context.findRenderObject() as RenderBox?;
  final best = stats.seasonBest;
  try {
    final photo = best?.photoPath == null
        ? null
        : await resolveImage(imageProvider(best!.photoPath!));
    final rec = ui.PictureRecorder();
    SeasonCardPainter(
      stats: stats,
      angler: me.name,
      photo: photo,
      bestFish: best == null ? null : repo.maybeFish(best.fishId)?.name,
    ).paint(Canvas(rec), const Size(shareWidth, shareHeight));
    final img = await rec.endRecording().toImage(
      shareWidth.toInt(),
      shareHeight.toInt(),
    );
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    photo?.dispose();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/supina-sezona-${stats.year}.png');
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        text: trf(
          'Moja sezóna {0}: {1} úlovkov, '
          '{2} rôznych rýb. {3}',
          [stats.year, stats.catches.length, stats.distinctFish, shareHashtags],
        ),
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(trf('Sezónu sa nepodarilo zdieľať: {0}', [e]))),
    );
  }
}
