import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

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
