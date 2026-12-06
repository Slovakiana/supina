import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Nové náhodné ID (UUID v4) z appky: úlovok má rovnaké ID v telefóne
/// aj na serveri, takže opakované odoslanie nevytvorí duplikát.
String newId() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

/// Fotka na nahratie: otočená podľa EXIF, zmenšená na [maxSide] a znova
/// zakódovaná do JPEG BEZ metadát (zahodí GPS polohu lovného miesta,
/// model telefónu a pod.).
Future<Uint8List> cleanPhoto(String path, {int maxSide = 2400}) async {
  final bytes = await File(path).readAsBytes();
  return compute(_clean, (bytes, maxSide));
}

Uint8List _clean((Uint8List, int) args) {
  final (bytes, maxSide) = args;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Fotku sa nepodarilo načítať.');
  }
  var out = img.bakeOrientation(decoded);
  final long = max(out.width, out.height);
  if (long > maxSide) {
    out = out.width >= out.height
        ? img.copyResize(
            out,
            width: maxSide,
            interpolation: img.Interpolation.average,
          )
        : img.copyResize(
            out,
            height: maxSide,
            interpolation: img.Interpolation.average,
          );
  }
  out.exif = img.ExifData(); // žiadne metadáta
  return img.encodeJpg(out, quality: 88);
}

/// Čo prezradí stará fotka z galérie: kedy a približne kde vznikla.
/// Miesto ostane v telefóne (len na počasie), na server nejde.
class PhotoMeta {
  const PhotoMeta({this.takenAt, this.lat, this.lon});
  final DateTime? takenAt;
  final double? lat;
  final double? lon;
}

Future<PhotoMeta> readPhotoMeta(String path) => compute(_meta, path);

PhotoMeta _meta(String path) {
  try {
    final file = File(path);
    // EXIF je na začiatku súboru; celú fotku netreba čítať.
    final raf = file.openSync();
    final head = raf.readSync(256 * 1024);
    raf.closeSync();
    final exif = img.decodeJpgExif(head);
    if (exif == null) return const PhotoMeta();
    DateTime? taken;
    final raw = (exif.exifIfd['DateTimeOriginal'] ?? exif.imageIfd['DateTime'])
        ?.toString()
        .trim();
    final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2})[ T](\d{2}):(\d{2}):(\d{2})')
        .firstMatch(raw ?? '');
    if (m != null) {
      final p = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
      final t = DateTime(p[0], p[1], p[2], p[3], p[4], p[5]);
      if (t.year > 1990 && !t.isAfter(DateTime.now())) taken = t;
    }
    double? coord(String key, String refKey, String negative) {
      final v = exif.gpsIfd[key];
      if (v == null || v.length < 3) return null;
      final d = v.toDouble(0) + v.toDouble(1) / 60 + v.toDouble(2) / 3600;
      final ref = exif.gpsIfd[refKey]?.toString().trim();
      return ref == negative ? -d : d;
    }

    return PhotoMeta(
      takenAt: taken,
      lat: coord('GPSLatitude', 'GPSLatitudeRef', 'S'),
      lon: coord('GPSLongitude', 'GPSLongitudeRef', 'W'),
    );
  } catch (_) {
    return const PhotoMeta();
  }
}

const _blurKey = 'blur_background';

/// Rozmazávať pozadie fotiek pred zverejnením (predvolene áno).
Future<bool> blurBackgroundDefault() async =>
    (await SharedPreferences.getInstance()).getBool(_blurKey) ?? true;

Future<void> setBlurBackgroundDefault(bool v) async =>
    (await SharedPreferences.getInstance()).setBool(_blurKey, v);

/// Kópia fotky s rozmazaným okolím: ryba v strede (kde je rámček
/// foťáka) ostane ostrá, breh, stromy a budovy sa rozmažú, aby nebolo
/// poznať revír. Originál ostáva v telefóne (mozog porovnáva ten).
///
/// [cx], [cy] je stred ostrej časti (0–1, predvolene stred fotky, kde je
/// rámček foťáka), [size] jej veľkosť (1 = rámček na celú šírku).
Future<String> blurBackground(
  String path, {
  double cx = 0.5,
  double cy = 0.5,
  double size = 1,
}) async {
  final bytes = await File(path).readAsBytes();
  final out = await compute(_blurJpg, (bytes, cx, cy, size));
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/supina-blur-${newId()}.jpg');
  await file.writeAsBytes(out);
  return file.path;
}

Uint8List _blurJpg((Uint8List, double, double, double) args) {
  final (bytes, cx, cy, size) = args;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Fotku sa nepodarilo načítať.');
  }
  var image = img.bakeOrientation(decoded);
  if (max(image.width, image.height) > 2400) {
    image = image.width >= image.height
        ? img.copyResize(image, width: 2400)
        : img.copyResize(image, height: 2400);
  }
  return img.encodeJpg(
    blurOutsideFish(image, cx: cx, cy: cy, size: size),
    quality: 90,
  );
}

/// Rozmaže všetko mimo elipsy okolo rámčeka ryby (pomer 2,4 : 1 na
/// takmer celú šírku), s plynulým prechodom.
img.Image blurOutsideFish(
  img.Image image, {
  double cx = 0.5,
  double cy = 0.5,
  double size = 1,
}) {
  final w = image.width, h = image.height;
  // Silné rozmazanie lacno: zmenšiť, rozmazať, zväčšiť.
  final small = img.copyResize(
    image,
    width: max(8, w ~/ 16),
    height: max(8, h ~/ 16),
    interpolation: img.Interpolation.average,
  );
  final blurred = img.copyResize(
    img.gaussianBlur(small, radius: 2),
    width: w,
    height: h,
    interpolation: img.Interpolation.linear,
  );
  final x0 = w * cx, y0 = h * cy;
  final rx = w * 0.5 * size;
  final ry = min(w * 0.3, h * 0.5) * size;
  final out = image.clone();
  for (var y = 0; y < h; y++) {
    final dy = (y - y0) / ry;
    for (var x = 0; x < w; x++) {
      final dx = (x - x0) / rx;
      final d = dx * dx + dy * dy;
      if (d <= 0.75) continue; // ryba: ostro
      final t = d >= 1.0 ? 1.0 : (d - 0.75) / 0.25; // 0 = ostro, 1 = rozmazané
      final b = blurred.getPixel(x, y);
      if (t == 1.0) {
        out.setPixel(x, y, b);
      } else {
        final o = image.getPixel(x, y);
        out.setPixelRgb(
          x,
          y,
          o.r + (b.r - o.r) * t,
          o.g + (b.g - o.g) * t,
          o.b + (b.b - o.b) * t,
        );
      }
    }
  }
  return out;
}
