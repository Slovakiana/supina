import 'dart:ui';

/// Obrys ryby s hlavou vpravo v jednotkovom štvorci (0–1).
///
/// Používa ho rám vo foťáku aj Šupina Art, aby výrez z fotky sedel
/// s tvarom na obraze.
Path unitFishPath() => Path()
  ..moveTo(0.97, 0.52)
  ..cubicTo(0.92, 0.30, 0.82, 0.12, 0.70, 0.10)
  ..cubicTo(0.58, 0.06, 0.45, 0.05, 0.35, 0.12)
  ..cubicTo(0.26, 0.18, 0.20, 0.32, 0.16, 0.40)
  ..lineTo(0.02, 0.12)
  ..quadraticBezierTo(0.06, 0.35, 0.08, 0.50)
  ..quadraticBezierTo(0.06, 0.65, 0.02, 0.88)
  ..lineTo(0.16, 0.60)
  ..cubicTo(0.24, 0.75, 0.42, 0.92, 0.60, 0.90)
  ..cubicTo(0.80, 0.88, 0.93, 0.70, 0.97, 0.52)
  ..close();

/// Pomer strán rámu ryby (šírka : výška).
const fishFrameAspect = 2.4;
