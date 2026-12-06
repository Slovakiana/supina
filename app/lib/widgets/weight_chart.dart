import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/stats.dart';
import '../models.dart';
import '../screens/catch_screen.dart';
import '../l10n.dart';

String _num(double v, int d) => v.toStringAsFixed(d).replaceAll('.', ',');

/// Rast ryby: váha alebo dĺžka v čase, kto ju kedy chytil a prírastok.
class GrowthChart extends StatefulWidget {
  const GrowthChart({super.key, required this.catches});

  /// Úlovky jednej ryby (poradie nevadí).
  final List<Catch> catches;

  @override
  State<GrowthChart> createState() => _GrowthChartState();
}

enum _Metric { weight, length }

class _GrowthChartState extends State<GrowthChart> {
  _Metric? _metric;
  int? _selected;

  List<(Catch, double)> _series(_Metric m) => [
    for (final c in widget.catches)
      if ((m == _Metric.weight ? c.weightKg : c.lengthCm) case final v?) (c, v),
  ]..sort((a, b) => a.$1.caughtAt.compareTo(b.$1.caughtAt));

  @override
  Widget build(BuildContext context) {
    final weights = _series(_Metric.weight);
    final lengths = _series(_Metric.length);
    final metric =
        _metric ?? (weights.length >= 2 ? _Metric.weight : _Metric.length);
    final points = metric == _Metric.weight ? weights : lengths;
    if (points.length < 2) return const SizedBox.shrink();
    final unit = metric == _Metric.weight ? 'kg' : 'cm';
    final digits = metric == _Metric.weight ? 1 : 0;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final repo = AppScope.of(context);
    final sel = _selected == null || _selected! >= points.length
        ? points.length - 1
        : _selected!;
    final (selCatch, selValue) = points[sel];
    final growth = growthOf([for (final (c, v) in points) (c.caughtAt, v)])!;
    final perYear = growth.perYear;
    final sign = growth.delta >= 0 ? '+' : '−';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (weights.length >= 2 && lengths.length >= 2)
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 8),
            child: SegmentedButton<_Metric>(
              segments: [
                ButtonSegment(value: _Metric.weight, label: Text(tr('Váha'))),
                ButtonSegment(value: _Metric.length, label: Text(tr('Dĺžka'))),
              ],
              selected: {metric},
              onSelectionChanged: (s) => setState(() {
                _metric = s.first;
                _selected = null;
              }),
            ),
          ),
        LayoutBuilder(
          builder: (context, box) {
            final painter = _ChartPainter(
              points: [for (final (c, v) in points) (c.caughtAt, v)],
              unit: unit,
              digits: digits,
              selected: sel,
              line: scheme.primary,
              grid: scheme.outlineVariant,
              label: theme.textTheme.bodySmall!.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            );
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => setState(
                () => _selected = painter.nearest(
                  d.localPosition,
                  Size(box.maxWidth, 180),
                ),
              ),
              child: SizedBox(
                height: 180,
                child: CustomPaint(painter: painter, size: Size.infinite),
              ),
            );
          },
        ),
        ListTile(
          dense: true,
          contentPadding: const EdgeInsets.only(left: 8),
          title: Text(
            '${_num(selValue, digits)} $unit · '
            '${DateFormat('d. M. yyyy', dateLocale).format(selCatch.caughtAt)}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            trf('Chytil {0}', [repo.anglerById(selCatch.anglerId).name]),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CatchScreen(catchId: selCatch.id),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
          child: Text(
            trf('Od prvého merania {0} za {1} dní', [
                  '$sign${_num(growth.delta.abs(), digits)} $unit',
                  growth.days,
                ]) +
                (perYear == null
                    ? '.'
                    : trf(' (asi {0} za rok).', [
                        '${perYear >= 0 ? '+' : '−'}'
                            '${_num(perYear.abs(), digits)} $unit',
                      ])),
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.points,
    required this.unit,
    required this.digits,
    required this.selected,
    required this.line,
    required this.grid,
    required this.label,
  });
  final List<(DateTime, double)> points;
  final String unit;
  final int digits;
  final int selected;
  final Color line;
  final Color grid;
  final TextStyle label;

  static DateFormat get _dateFmt => DateFormat('M/yy', dateLocale);
  static const _left = 48.0, _bottom = 22.0, _top = 10.0, _right = 12.0;

  late double _minV, _maxV, _t0, _span;

  void _scale() {
    var minV = points.map((p) => p.$2).reduce((a, b) => a < b ? a : b);
    var maxV = points.map((p) => p.$2).reduce((a, b) => a > b ? a : b);
    if (maxV - minV < 1) {
      minV -= 0.5;
      maxV += 0.5;
    }
    final pad = (maxV - minV) * 0.1;
    _minV = (minV - pad).clamp(0, double.infinity);
    _maxV = maxV + pad;
    _t0 = points.first.$1.millisecondsSinceEpoch.toDouble();
    final t1 = points.last.$1.millisecondsSinceEpoch.toDouble();
    _span = (t1 - _t0) == 0 ? 1.0 : t1 - _t0;
  }

  Offset _pos((DateTime, double) p, Size size) {
    final w = size.width - _left - _right;
    final h = size.height - _top - _bottom;
    return Offset(
      _left + (p.$1.millisecondsSinceEpoch - _t0) / _span * w,
      _top + (1 - (p.$2 - _minV) / (_maxV - _minV)) * h,
    );
  }

  /// Index bodu najbližšie k ťuknutiu (podľa vodorovnej osi).
  int nearest(Offset tap, Size size) {
    _scale();
    var best = 0;
    var dist = double.infinity;
    for (final (i, p) in points.indexed) {
      final d = (_pos(p, size).dx - tap.dx).abs();
      if (d < dist) {
        dist = d;
        best = i;
      }
    }
    return best;
  }

  void _text(Canvas canvas, String s, Offset at, {bool alignRight = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: label),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, alignRight ? at - Offset(tp.width, 0) : at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    _scale();
    final w = size.width - _left - _right;
    final h = size.height - _top - _bottom;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = _top + h * i / 3;
      canvas.drawLine(Offset(_left, y), Offset(_left + w, y), gridPaint);
      final v = _maxV - (_maxV - _minV) * i / 3;
      _text(
        canvas,
        '${_num(v, digits)} $unit',
        Offset(_left - 4, y - 7),
        alignRight: true,
      );
    }
    _text(
      canvas,
      _dateFmt.format(points.first.$1),
      Offset(_left, _top + h + 4),
    );
    _text(
      canvas,
      _dateFmt.format(points.last.$1),
      Offset(_left + w, _top + h + 4),
      alignRight: true,
    );

    final first = _pos(points.first, size);
    final path = Path()..moveTo(first.dx, first.dy);
    for (final p in points.skip(1)) {
      final o = _pos(p, size);
      path.lineTo(o.dx, o.dy);
    }
    // Jemná výplň pod čiarou.
    final fill = Path.from(path)
      ..lineTo(_pos(points.last, size).dx, _top + h)
      ..lineTo(first.dx, _top + h)
      ..close();
    canvas.drawPath(fill, Paint()..color = line.withValues(alpha: 0.10));
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke,
    );
    for (final (i, p) in points.indexed) {
      final o = _pos(p, size);
      if (i == selected) {
        canvas.drawLine(
          Offset(o.dx, _top),
          Offset(o.dx, _top + h),
          Paint()
            ..color = line.withValues(alpha: 0.35)
            ..strokeWidth = 1,
        );
        canvas.drawCircle(o, 7, Paint()..color = line);
        canvas.drawCircle(o, 3.5, Paint()..color = Colors.white);
      } else {
        canvas.drawCircle(o, 4, Paint()..color = line);
      }
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.points != points || old.selected != selected || old.line != line;
}
