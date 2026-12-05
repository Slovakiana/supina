import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;

/// Jednoduchý čiarový graf váhy ryby v čase.
class WeightChart extends StatelessWidget {
  const WeightChart({super.key, required this.points});

  /// Body (dátum, váha v kg); aspoň dva.
  final List<(DateTime, double)> points;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme.bodySmall!;
    return SizedBox(
      height: 180,
      child: CustomPaint(
        painter: _WeightChartPainter(
          points: [...points]..sort((a, b) => a.$1.compareTo(b.$1)),
          line: scheme.primary,
          grid: scheme.outlineVariant,
          label: text.copyWith(color: scheme.onSurfaceVariant),
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _WeightChartPainter extends CustomPainter {
  _WeightChartPainter({
    required this.points,
    required this.line,
    required this.grid,
    required this.label,
  });
  final List<(DateTime, double)> points;
  final Color line;
  final Color grid;
  final TextStyle label;

  static final _dateFmt = DateFormat('M/yy', 'sk');

  void _text(Canvas canvas, String s, Offset at, {bool alignRight = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: label),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, alignRight ? at - Offset(tp.width, 0) : at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    const left = 44.0, bottom = 22.0, top = 8.0, right = 12.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;

    var minW = points.map((p) => p.$2).reduce((a, b) => a < b ? a : b);
    var maxW = points.map((p) => p.$2).reduce((a, b) => a > b ? a : b);
    if (maxW - minW < 1) {
      minW -= 0.5;
      maxW += 0.5;
    }
    final pad = (maxW - minW) * 0.1;
    minW = (minW - pad).clamp(0, double.infinity);
    maxW += pad;

    final t0 = points.first.$1.millisecondsSinceEpoch.toDouble();
    final t1 = points.last.$1.millisecondsSinceEpoch.toDouble();
    final span = (t1 - t0) == 0 ? 1.0 : t1 - t0;

    Offset pos((DateTime, double) p) => Offset(
      left + (p.$1.millisecondsSinceEpoch - t0) / span * w,
      top + (1 - (p.$2 - minW) / (maxW - minW)) * h,
    );

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = top + h * i / 3;
      canvas.drawLine(Offset(left, y), Offset(left + w, y), gridPaint);
      final v = maxW - (maxW - minW) * i / 3;
      _text(
        canvas,
        '${v.toStringAsFixed(1)} kg',
        Offset(left - 4, y - 7),
        alignRight: true,
      );
    }
    _text(canvas, _dateFmt.format(points.first.$1), Offset(left, top + h + 4));
    _text(
      canvas,
      _dateFmt.format(points.last.$1),
      Offset(left + w, top + h + 4),
      alignRight: true,
    );

    final path = Path()..moveTo(pos(points.first).dx, pos(points.first).dy);
    for (final p in points.skip(1)) {
      final o = pos(p);
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke,
    );
    for (final p in points) {
      canvas.drawCircle(pos(p), 4, Paint()..color = line);
    }
  }

  @override
  bool shouldRepaint(_WeightChartPainter old) => old.points != points;
}
