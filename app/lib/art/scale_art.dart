import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/fish_shape.dart';
import '../l10n.dart';
import '../models.dart' show speciesLabel;

/// Šupina Art: z fotky ryby vytvorí obraz na potlač (tričko, mikina…)
/// s menom ryby, mierami, kto ju chytil a kedy.
///
/// Všetko sa kreslí vektorovo podľa malej vzorky fotky, takže obraz je
/// ostrý v akomkoľvek rozlíšení. Rozmery sú v jednotkách šírky (1000 u),
/// pomer strán 5 : 6 (pri exporte 4500 × 5400 px = 15 × 18 palcov pri 300 DPI).

enum ArtStyle {
  scales('Šupiny', Icons.blur_on),
  halftone('Raster', Icons.grain),
  engraving('Rytina', Icons.waves);

  const ArtStyle(this._label, this.icon);
  final String _label;
  String get label => tr(_label);
  final IconData icon;
}

enum ArtBackground {
  dark('Tmavé', Color(0xFF0C1F1B), Color(0xFFF3E9D2)),
  light('Svetlé', Color(0xFFF4EEE3), Color(0xFF13211D)),
  darkShirt('Na tmavé tričko', null, Color(0xFFF3E9D2)),
  lightShirt('Na svetlé tričko', null, Color(0xFF13211D));

  const ArtBackground(this._label, this.paper, this.ink);
  final String _label;
  String get label => tr(_label);

  /// Farba pozadia; `null` = priehľadné (na potlač).
  final Color? paper;
  final Color ink;
  bool get lightInk => ink.computeLuminance() > 0.5;
}

/// Pomer výšky k šírke obrazu.
const artAspect = 1.2;

/// Rozlíšenie na potlač (šírka v px).
const artPrintWidth = 4500;

/// Texty na obraze.
class ArtData {
  const ArtData({
    required this.fishName,
    required this.species,
    required this.anglerName,
    required this.namedByName,
    required this.waterName,
    required this.caughtAt,
    this.weightKg,
    this.lengthCm,
  });

  final String fishName;
  final String species;
  final String anglerName;
  final String namedByName;
  final String waterName;
  final DateTime caughtAt;
  final double? weightKg;
  final double? lengthCm;
}

/// Malá vzorka fotky (výrez ryby) na odčítanie farieb a jasu.
class PhotoSample {
  PhotoSample(this.width, this.height, this.rgba) {
    final lums = <double>[];
    for (var i = 0; i < rgba.length; i += 4 * 7) {
      lums.add(_lum(rgba[i], rgba[i + 1], rgba[i + 2]));
    }
    lums.sort();
    _lo = lums[(lums.length * 0.04).floor()];
    _hi = math.max(_lo + 0.05, lums[(lums.length * 0.96).floor()]);
  }

  /// Náhradná „ryba“, keď úlovok nemá fotku: zlatistý kapor s chrbtom
  /// tmavším ako brucho, odlišný pre každú rybu.
  factory PhotoSample.procedural(int seed) {
    const w = 240, h = 100;
    final r = math.Random(seed);
    final blobs = [
      for (var i = 0; i < 14; i++)
        (
          r.nextDouble(),
          r.nextDouble(),
          0.04 + r.nextDouble() * 0.12,
          r.nextDouble() * 0.5 - 0.25,
        ),
    ];
    const back = Color(0xFF4A4522);
    const gold = Color(0xFFD9A441);
    const belly = Color(0xFFEEDFB8);
    final px = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final u = x / w, v = y / h;
        var c = v < 0.55
            ? Color.lerp(back, gold, v / 0.55)!
            : Color.lerp(gold, belly, (v - 0.55) / 0.45)!;
        var shade = 0.0;
        for (final (bx, by, br, bs) in blobs) {
          final d = math.sqrt(
            math.pow((u - bx) * 2.4, 2) + math.pow(v - by, 2),
          );
          if (d < br) shade += bs * (1 - d / br);
        }
        c = shade > 0
            ? Color.lerp(c, Colors.white, shade.clamp(0, 0.6))!
            : Color.lerp(c, Colors.black, (-shade).clamp(0, 0.6))!;
        final i = (y * w + x) * 4;
        px[i] = _byte(c.r);
        px[i + 1] = _byte(c.g);
        px[i + 2] = _byte(c.b);
        px[i + 3] = 255;
      }
    }
    return PhotoSample(w, h, px);
  }

  final int width;
  final int height;
  final Uint8List rgba;
  late final double _lo;
  late final double _hi;

  static int _byte(double v) => (v * 255).round().clamp(0, 255);
  static double _lum(int r, int g, int b) =>
      (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;

  int _index(double u, double v) {
    final x = (u.clamp(0.0, 1.0) * (width - 1)).round();
    final y = (v.clamp(0.0, 1.0) * (height - 1)).round();
    return (y * width + x) * 4;
  }

  Color colorAt(double u, double v) {
    final i = _index(u, v);
    return Color.fromARGB(255, rgba[i], rgba[i + 1], rgba[i + 2]);
  }

  /// Priemerná farba v okolí bodu (polomer v pomere k šírke vzorky).
  Color averageAt(double u, double v, double radius) {
    var r = 0, g = 0, b = 0, n = 0;
    for (var dy = -2; dy <= 2; dy++) {
      for (var dx = -2; dx <= 2; dx++) {
        final i = _index(u + dx * radius / 2, v + dy * radius * 2.4 / 2);
        r += rgba[i];
        g += rgba[i + 1];
        b += rgba[i + 2];
        n++;
      }
    }
    return Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
  }

  /// Jas 0–1, roztiahnutý na celý rozsah fotky (lepší kontrast).
  double lumAt(double u, double v) {
    final i = _index(u, v);
    final l = _lum(rgba[i], rgba[i + 1], rgba[i + 2]);
    return ((l - _lo) / (_hi - _lo)).clamp(0.0, 1.0);
  }
}

/// Načíta obrázok z [provider] (sieť alebo súbor) ako ui.Image.
Future<ui.Image> resolveImage(ImageProvider provider) {
  final done = Completer<ui.Image>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!done.isCompleted) done.complete(info.image.clone());
      info.dispose();
      stream.removeListener(listener);
    },
    onError: (e, st) {
      if (!done.isCompleted) done.completeError(e, st);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return done.future;
}

/// Rozmery obrázka v pixeloch.
Future<Size> imageSizeOf(ImageProvider provider) async {
  final img = await resolveImage(provider);
  final size = Size(img.width.toDouble(), img.height.toDouble());
  img.dispose();
  return size;
}

/// Vyreže z fotky oblasť rámu ryby (ako vo foťáku) a zmenší ju.
/// [mirror] otočí rybu tak, aby mala hlavu vpravo. [crop] je vlastný
/// výrez v pomere k fotke (0–1); bez neho sa použije rám z foťáku.
Future<PhotoSample> samplePhoto(
  ImageProvider provider, {
  bool mirror = false,
  Rect? crop,
}) async {
  final img = await resolveImage(provider);
  const w = 240, h = 100;
  final iw = img.width.toDouble(), ih = img.height.toDouble();
  var fw = iw * 0.92;
  var fh = fw / fishFrameAspect;
  if (fh > ih * 0.7) {
    fh = ih * 0.7;
    fw = fh * fishFrameAspect;
  }
  final src = crop != null
      ? Rect.fromLTRB(
          crop.left * iw,
          crop.top * ih,
          crop.right * iw,
          crop.bottom * ih,
        )
      : Rect.fromCenter(center: Offset(iw / 2, ih / 2), width: fw, height: fh);
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  if (mirror) {
    canvas
      ..translate(w.toDouble(), 0)
      ..scale(-1, 1);
  }
  canvas.drawImageRect(
    img,
    src,
    const Rect.fromLTWH(0, 0, w + 0.0, h + 0.0),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final out = await rec.endRecording().toImage(w, h);
  final bytes = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
  img.dispose();
  out.dispose();
  return PhotoSample(w, h, bytes!.buffer.asUint8List());
}

String _num(double v, int digits) =>
    v.toStringAsFixed(digits).replaceAll('.', ',');

String _date(DateTime d) => '${d.day}. ${d.month}. ${d.year}';

Color _lighten(Color c, double t) => Color.lerp(c, Colors.white, t)!;
Color _darken(Color c, double t) => Color.lerp(c, Colors.black, t)!;

/// Zosýti a pridá kontrast farbám z fotky, aby obraz pôsobil živšie.
Color _enhance(Color c) {
  final hsl = HSLColor.fromColor(c);
  final l = ((hsl.lightness - 0.5) * 1.25 + 0.5).clamp(0.08, 0.92);
  return hsl
      .withSaturation((hsl.saturation * 1.3).clamp(0.0, 1.0))
      .withLightness(l)
      .toColor();
}

class ScaleArtPainter extends CustomPainter {
  ScaleArtPainter({
    required this.data,
    required this.photo,
    required this.style,
    required this.background,
  });

  final ArtData data;
  final PhotoSample photo;
  final ArtStyle style;
  final ArtBackground background;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final u = w / 1000; // dizajnová jednotka
    final ink = background.ink;
    if (background.paper case final paper?) {
      canvas.drawRect(Offset.zero & size, Paint()..color = paper);
    }

    // Hlavička
    _text(
      canvas,
      trf('ŠUPINA  ·  {0}', [data.waterName.toUpperCase()]),
      cx: w / 2,
      top: 56 * u,
      size: 22 * u,
      color: ink.withValues(alpha: 0.6),
      weight: FontWeight.w600,
      spacing: 8 * u,
      maxWidth: w * 0.9,
    );

    // Ryba
    final fw = w * 0.9;
    final fh = fw / fishFrameAspect;
    final fr = Rect.fromLTWH((w - fw) / 2, 130 * u, fw, fh);
    final toFrame = Matrix4.identity()
      ..translateByDouble(fr.left, fr.top, 0, 1)
      ..scaleByDouble(fw, fh, 1, 1);
    final fish = unitFishPath().transform(toFrame.storage);
    canvas
      ..save()
      ..clipPath(fish);
    switch (style) {
      case ArtStyle.scales:
        _scales(canvas, fr);
      case ArtStyle.halftone:
        _halftone(canvas, fr, ink);
      case ArtStyle.engraving:
        _engraving(canvas, fr, ink);
    }
    // Žiabre
    canvas.drawPath(
      Path()
        ..moveTo(fr.left + fw * 0.79, fr.top + fh * 0.16)
        ..quadraticBezierTo(
          fr.left + fw * 0.74,
          fr.top + fh * 0.5,
          fr.left + fw * 0.80,
          fr.top + fh * 0.84,
        ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4 * u
        ..strokeCap = StrokeCap.round
        ..color = (style == ArtStyle.scales ? Colors.black : ink).withValues(
          alpha: 0.45,
        ),
    );
    canvas.restore();
    canvas.drawPath(
      fish,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * u
        ..strokeJoin = StrokeJoin.round
        ..color = ink.withValues(alpha: 0.9),
    );
    // Oko
    final eye = Offset(fr.left + fw * 0.875, fr.top + fh * 0.38);
    canvas
      ..drawCircle(eye, fh * 0.042, Paint()..color = ink)
      ..drawCircle(
        eye,
        fh * 0.018,
        Paint()
          ..color =
              background.paper ??
              (background.lightInk
                  ? const Color(0xFF0C1F1B)
                  : const Color(0xFFF4EEE3)),
      );

    // Meno ryby, čo najväčšie, aby sa zmestilo
    final name = data.fishName.toUpperCase();
    var nameSize = 150 * u;
    while (nameSize > 40 * u &&
        _measure(name, nameSize, 6 * u, FontWeight.w900) > w * 0.88) {
      nameSize *= 0.92;
    }
    var y = fr.bottom + 70 * u;
    y += _text(
      canvas,
      name,
      cx: w / 2,
      top: y,
      size: nameSize,
      color: ink,
      weight: FontWeight.w900,
      spacing: 6 * u,
    );
    y += 14 * u;
    y += _text(
      canvas,
      speciesLabel(data.species),
      cx: w / 2,
      top: y,
      size: 40 * u,
      color: ink.withValues(alpha: 0.75),
      italic: true,
    );

    // Oddeľovač s kosoštvorcom
    y += 44 * u;
    final line = Paint()
      ..color = ink.withValues(alpha: 0.35)
      ..strokeWidth = 2 * u;
    canvas
      ..drawLine(Offset(w * 0.28, y), Offset(w * 0.47, y), line)
      ..drawLine(Offset(w * 0.53, y), Offset(w * 0.72, y), line)
      ..save()
      ..translate(w / 2, y)
      ..rotate(math.pi / 4)
      ..drawRect(
        Rect.fromCenter(center: Offset.zero, width: 14 * u, height: 14 * u),
        Paint()..color = Brand.amber,
      )
      ..restore();

    // Miery
    y += 46 * u;
    final stats = [
      (
        tr('VÁHA'),
        data.weightKg == null ? '–' : '${_num(data.weightKg!, 1)} kg',
      ),
      (
        tr('DĹŽKA'),
        data.lengthCm == null ? '–' : '${_num(data.lengthCm!, 0)} cm',
      ),
      (tr('CHYTENÁ'), _date(data.caughtAt)),
    ];
    var statH = 0.0;
    for (final (i, (label, value)) in stats.indexed) {
      final cx = w * (1 + 2 * i) / 6;
      final vh = _text(
        canvas,
        value,
        cx: cx,
        top: y,
        size: 56 * u,
        color: ink,
        weight: FontWeight.w800,
        maxWidth: w / 3.2,
      );
      final lh = _text(
        canvas,
        label,
        cx: cx,
        top: y + vh + 8 * u,
        size: 20 * u,
        color: ink.withValues(alpha: 0.55),
        weight: FontWeight.w600,
        spacing: 6 * u,
      );
      statH = math.max(statH, vh + 8 * u + lh);
    }

    // Kto ju chytil a pomenoval
    y += statH + 56 * u;
    final same = data.anglerName == data.namedByName;
    y += _text(
      canvas,
      same
          ? trf('Chytil a pomenoval {0}', [data.anglerName])
          : trf('Chytil {0}', [data.anglerName]),
      cx: w / 2,
      top: y,
      size: 36 * u,
      color: ink,
      weight: FontWeight.w600,
      maxWidth: w * 0.9,
    );
    if (!same) {
      _text(
        canvas,
        trf('Pomenoval {0}', [data.namedByName]),
        cx: w / 2,
        top: y + 10 * u,
        size: 26 * u,
        color: ink.withValues(alpha: 0.6),
        maxWidth: w * 0.9,
      );
    }

    // Pätička: malá ryba + značka
    final fy = w * artAspect - 70 * u;
    final mark = Matrix4.identity()
      ..translateByDouble(w / 2 - 110 * u, fy - 2 * u, 0, 1)
      ..scaleByDouble(58 * u, 58 * u / fishFrameAspect, 1, 1);
    canvas.drawPath(
      unitFishPath().transform(mark.storage),
      Paint()..color = Brand.amber,
    );
    _text(
      canvas,
      'ŠUPINA',
      cx: w / 2 + 30 * u,
      top: fy - 6 * u,
      size: 26 * u,
      color: ink.withValues(alpha: 0.8),
      weight: FontWeight.w800,
      spacing: 10 * u,
    );
  }

  /// Šupiny ako mozaika vo farbách ryby. Kreslia sa od chvosta k hlave,
  /// takže predné šupiny prekrývajú zadné ako na skutočnom kaprovi.
  void _scales(Canvas c, Rect r) {
    c.drawRect(
      r,
      Paint()..color = _darken(_enhance(photo.colorAt(.5, .5)), .3),
    );
    final s = r.height / 10.5;
    final dx = s * 1.05, dy = s * 0.92;
    final headStart = r.left + r.width * 0.78;
    final fill = Paint();
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.06;
    final shine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.07
      ..strokeCap = StrokeCap.round;
    for (var col = 0; ; col++) {
      final x = r.left - s * 0.5 + col * dx;
      if (x > headStart + s * 0.3) break;
      for (var row = 0; ; row++) {
        final y = r.top - s + row * dy + (col.isOdd ? dy / 2 : 0);
        if (y > r.bottom + s) break;
        final base = _enhance(
          photo.averageAt(
            (x - r.left) / r.width,
            (y - r.top) / r.height,
            s / r.width,
          ),
        );
        final center = Offset(x, y);
        fill.shader = ui.Gradient.radial(
          center.translate(-s * 0.35, -s * 0.1),
          s * 1.15,
          [_lighten(base, 0.22), base, _darken(base, 0.4)],
          [0, 0.55, 1],
        );
        c.drawCircle(center, s, fill);
        rim.color = _darken(base, 0.55).withValues(alpha: 0.85);
        c.drawCircle(center, s, rim);
        shine.color = _lighten(base, 0.45).withValues(alpha: 0.75);
        c.drawArc(
          Rect.fromCircle(center: center, radius: s * 0.8),
          math.pi * 0.7,
          math.pi * 0.6,
          false,
          shine,
        );
      }
    }
    // Hlava bez šupín
    final head = Rect.fromLTRB(headStart + s * 0.2, r.top, r.right, r.bottom);
    c.drawRect(
      head,
      Paint()
        ..shader = ui.Gradient.linear(
          head.topCenter,
          head.bottomCenter,
          [
            _darken(_enhance(photo.colorAt(0.9, 0.2)), 0.25),
            _enhance(photo.colorAt(0.9, 0.55)),
            _lighten(_enhance(photo.colorAt(0.9, 0.85)), 0.15),
          ],
          [0, 0.5, 1],
        ),
    );
  }

  /// Raster z bodiek: veľkosť bodky podľa jasu fotky.
  void _halftone(Canvas c, Rect r, Color ink) {
    final step = r.width / 105;
    final dot = Paint();
    final lightInk = background.lightInk;
    for (var row = 0; ; row++) {
      final y = r.top + row * step * 0.866;
      if (y > r.bottom + step) break;
      final shift = row.isOdd ? step / 2 : 0.0;
      for (var x = r.left + shift; x <= r.right + step; x += step) {
        final l = photo.lumAt((x - r.left) / r.width, (y - r.top) / r.height);
        final t = lightInk ? l : 1 - l;
        final radius = step * 0.6 * math.pow(t, 0.85);
        if (radius < step * 0.05) continue;
        dot.color = Color.lerp(Brand.amber, ink, t)!;
        c.drawCircle(Offset(x, y), radius, dot);
      }
    }
  }

  /// Rytina: vodorovné línie, ktorých hrúbka a reliéf kopírujú jas fotky.
  void _engraving(Canvas c, Rect r, Color ink) {
    final gap = r.height / 44;
    const samples = 240;
    final lightInk = background.lightInk;
    final p = Paint()..color = ink;
    for (var y = r.top - gap; y <= r.bottom + gap; y += gap) {
      final v = ((y - r.top) / r.height).clamp(0.0, 1.0);
      final top = <Offset>[], bottom = <Offset>[];
      for (var i = 0; i <= samples; i++) {
        final uu = i / samples;
        final x = r.left + r.width * uu;
        final l = photo.lumAt(uu, v);
        final t = lightInk ? l : 1 - l;
        final thick = gap * (0.05 + 0.4 * t);
        // Telo ryby je oblé: línie sa pri chrbte a bruchu ohýbajú.
        final bulge = math.sin(math.pi * uu) * (v - 0.5) * gap * 2.2;
        final relief = -(t - 0.5) * gap * 0.6;
        final cy = y + bulge + relief;
        top.add(Offset(x, cy - thick));
        bottom.add(Offset(x, cy + thick));
      }
      c.drawPath(Path()..addPolygon([...top, ...bottom.reversed], true), p);
    }
  }

  static TextPainter _layout(
    String s,
    double size,
    double spacing,
    FontWeight weight, {
    Color color = Colors.black,
    bool italic = false,
    double? maxWidth,
  }) => TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(
        fontSize: size,
        color: color,
        fontWeight: weight,
        letterSpacing: spacing,
        fontStyle: italic ? FontStyle.italic : FontStyle.normal,
        height: 1.05,
        fontFamily: 'Roboto',
      ),
    ),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: maxWidth ?? double.infinity);

  static double _measure(
    String s,
    double size,
    double spacing,
    FontWeight weight,
  ) => _layout(s, size, spacing, weight).width;

  /// Vycentrovaný text; vráti jeho výšku.
  static double _text(
    Canvas c,
    String s, {
    required double cx,
    required double top,
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w400,
    double spacing = 0,
    bool italic = false,
    double? maxWidth,
  }) {
    final tp = _layout(
      s,
      size,
      spacing,
      weight,
      color: color,
      italic: italic,
      maxWidth: maxWidth,
    );
    tp.paint(c, Offset(cx - tp.width / 2, top));
    return tp.height;
  }

  @override
  bool shouldRepaint(ScaleArtPainter old) =>
      old.style != style ||
      old.background != background ||
      old.photo != photo ||
      old.data != data;
}

/// Vykreslí obraz v plnom rozlíšení a vráti PNG.
Future<Uint8List> renderArtPng(
  ScaleArtPainter painter, {
  int width = artPrintWidth,
}) async {
  final height = (width * artAspect).round();
  final rec = ui.PictureRecorder();
  painter.paint(Canvas(rec), Size(width.toDouble(), height.toDouble()));
  final img = await rec.endRecording().toImage(width, height);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return bytes!.buffer.asUint8List();
}
