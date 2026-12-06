import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../l10n.dart';

/// Rýchla kontrola fotky ešte pri vode, kým je ryba v podložke.
///
/// Mozog potrebuje ostrý vzor šupín bez odleskov. Prahy sú nastavené na
/// skutočných fotkách z brehu: ostré fotky majú ostrosť 350–1500,
/// rozmazané pod 10 (docs/mozog-architektura.md).
class PhotoQuality {
  const PhotoQuality({
    required this.sharpness,
    required this.glarePct,
    required this.brightness,
  });

  /// Rozptyl Laplaciánu stredu fotky (640 px na šírku).
  final double sharpness;

  /// Percento prepálených bodov (odlesky na mokrej rybe).
  final double glarePct;

  /// Priemerný jas 0–255.
  final double brightness;

  static const minSharpness = 80.0;
  static const maxGlarePct = 8.0;
  static const minBrightness = 28.0;

  List<String> get problems => [
    if (sharpness < minSharpness)
      tr('Fotka je rozmazaná. Podrž telefón pevne a počkaj, kým zaostrí.'),
    if (glarePct > maxGlarePct)
      tr(
        'Na rybe sú silné odlesky. Natoč ju alebo seba, aby slnko '
        'ani blesk nesvietili priamo na šupiny.',
      ),
    if (brightness < minBrightness)
      tr('Fotka je príliš tmavá. Posvieť si čelovkou zboku, nie spredu.'),
  ];

  bool get ok => problems.isEmpty;
}

/// Skontroluje fotku v samostatnom vlákne (nezasekne appku).
Future<PhotoQuality?> checkPhoto(String path) async {
  try {
    final bytes = await File(path).readAsBytes();
    return await compute(analyzePhoto, bytes);
  } on Exception catch (e) {
    debugPrint('kontrola fotky: $e');
    return null;
  }
}

PhotoQuality? analyzePhoto(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final small = img.copyResize(
    img.bakeOrientation(decoded),
    width: 640,
    interpolation: img.Interpolation.average,
  );
  final w = small.width, h = small.height;
  // Stred fotky, kde býva ryba (bez okrajov s pozadím).
  final x0 = (w * 0.1).round(), x1 = (w * 0.9).round();
  final y0 = (h * 0.2).round(), y1 = (h * 0.8).round();
  final cw = x1 - x0, ch = y1 - y0;
  final lum = Float64List(cw * ch);
  var sum = 0.0;
  var glare = 0;
  for (var y = 0; y < ch; y++) {
    for (var x = 0; x < cw; x++) {
      final p = small.getPixel(x0 + x, y0 + y);
      final l = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
      lum[y * cw + x] = l;
      sum += l;
      if (l >= 250) glare++;
    }
  }
  var n = 0;
  var mean = 0.0, m2 = 0.0;
  for (var y = 1; y < ch - 1; y++) {
    for (var x = 1; x < cw - 1; x++) {
      final i = y * cw + x;
      final v =
          lum[i - cw] + lum[i + cw] + lum[i - 1] + lum[i + 1] - 4 * lum[i];
      n++;
      final d = v - mean;
      mean += d / n;
      m2 += d * (v - mean);
    }
  }
  return PhotoQuality(
    sharpness: n > 1 ? m2 / (n - 1) : 0,
    glarePct: 100 * glare / (cw * ch),
    brightness: sum / (cw * ch),
  );
}
