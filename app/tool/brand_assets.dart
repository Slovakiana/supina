// Kreslenie ikony appky a úvodnej obrazovky (značka Šupiny).
// Obrázky vyrobí test/brand_assets_test.dart (spúšťa sa len s
// RENDER_ASSETS=1), potom ich tool/icons.py rozkopíruje do platforiem.
import 'dart:math';
import 'dart:ui';

import 'package:supina/theme.dart';
import 'package:supina/widgets/fish_shape.dart';

/// Ryba so šupinami v štvorci [size]; [scale] = podiel šírky ryby.
void paintFishMark(Canvas canvas, double size, {double scale = 0.78}) {
  final w = size * scale;
  final h = w / fishFrameAspect * 1.25; // trochu bacuľatejšia ako rám
  canvas.save();
  canvas.translate((size - w) / 2, (size - h) / 2);
  canvas.scale(w, h);
  final fish = unitFishPath();
  canvas.drawPath(fish, Paint()..color = Brand.amber);
  // Šupiny: polkruhy otvorené k hlave, v radoch posunutých o pol šupiny.
  canvas.clipPath(fish);
  final scalePaint = Paint()
    ..color = const Color(0xFFFFD48A)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.022;
  final aspect = w / h; // jednotkový štvorec je natiahnutý do šírky
  const ry = 0.13;
  final rx = ry / aspect;
  for (var row = 0; row < 8; row++) {
    final y = -0.02 + row * ry * 0.95;
    for (var col = 0; col < 10; col++) {
      final x = 0.24 + col * rx * 1.7 + (row.isOdd ? rx * 0.85 : 0);
      if (x > 0.80) continue; // hlava bez šupín
      canvas.drawArc(
        Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2),
        pi / 2,
        pi,
        false,
        scalePaint,
      );
    }
  }
  // Skrelová línia pri hlave.
  canvas.drawArc(
    Rect.fromCenter(center: const Offset(0.70, 0.5), width: 0.16, height: 0.9),
    -pi / 2.6,
    pi / 1.3,
    false,
    Paint()
      ..color = const Color(0xFFB9731F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.03,
  );
  // Oko.
  canvas.drawOval(
    Rect.fromCenter(
      center: const Offset(0.83, 0.40),
      width: 0.045,
      height: 0.08,
    ),
    Paint()..color = Brand.lake,
  );
  canvas.restore();
}

/// Pozadie ikony: hlboká voda.
void paintIconBackground(Canvas canvas, double size) {
  final rect = Rect.fromLTWH(0, 0, size, size);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = Gradient.linear(Offset.zero, Offset(size, size), const [
        Color(0xFF137262),
        Color(0xFF0A3F35),
      ]),
  );
}
