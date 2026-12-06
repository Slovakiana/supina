import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app_scope.dart';
import '../art/scale_art.dart';
import '../models.dart';
import '../widgets/catch_tile.dart';
import '../widgets/fish_shape.dart';
import '../l10n.dart';

/// Šupina Art: náhľad obrazu z úlovku, výber štýlu a pozadia, export
/// v rozlíšení na potlač.
class ArtScreen extends StatefulWidget {
  const ArtScreen({super.key, required this.catchId});
  final String catchId;

  @override
  State<ArtScreen> createState() => _ArtScreenState();
}

class _ArtScreenState extends State<ArtScreen> {
  ArtStyle _style = ArtStyle.scales;
  ArtBackground _bg = ArtBackground.dark;
  PhotoSample? _photo;
  Rect? _crop;
  bool? _mirror;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_photo == null && _mirror == null) _load();
  }

  Catch? get _catch => AppScope.of(context).catchById(widget.catchId);

  Future<void> _load() async {
    final c = _catch;
    if (c == null) return;
    _mirror ??= c.side == FishSide.left;
    PhotoSample sample;
    final path = c.photoPath;
    if (path == null) {
      sample = PhotoSample.procedural(c.fishId.hashCode);
    } else {
      try {
        sample = await samplePhoto(
          imageProvider(path),
          mirror: _mirror!,
          crop: _crop,
        );
      } catch (_) {
        sample = PhotoSample.procedural(c.fishId.hashCode);
      }
    }
    if (mounted) setState(() => _photo = sample);
  }

  ArtData _data(Catch c) {
    final repo = AppScope.of(context);
    final fish = repo.fishById(c.fishId);
    return ArtData(
      fishName: fish.name,
      species: fish.species,
      anglerName: repo.anglerById(c.anglerId).name,
      namedByName: repo.anglerById(fish.namedById).name,
      waterName: repo.waterById(fish.waterId).name,
      caughtAt: c.caughtAt,
      weightKg: c.weightKg,
      lengthCm: c.lengthCm,
    );
  }

  Future<void> _editCrop(String path) async {
    final result = await Navigator.of(context).push<FishCrop>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) =>
            FishCropScreen(photoPath: path, mirror: _mirror ?? false),
      ),
    );
    if (result == null) return;
    setState(() {
      _crop = result.crop;
      _mirror = result.mirror;
      _photo = null;
    });
    await _load();
  }

  Future<void> _export(Catch c) async {
    final photo = _photo;
    if (photo == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final box = context.findRenderObject() as RenderBox?;
    final data = _data(c);
    setState(() => _busy = true);
    try {
      final png = await renderArtPng(
        ScaleArtPainter(
          data: data,
          photo: photo,
          style: _style,
          background: _bg,
        ),
      );
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/supina-${_slug(data.fishName)}-${_style.name}-'
        '${_bg.name}.png',
      );
      await file.writeAsBytes(png);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          title: trf('Šupina Art – {0}', [data.fishName]),
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(trf('Export zlyhal: {0}', [e]))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _catch;
    if (c == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(tr('Úlovok už neexistuje.'))),
      );
    }
    final theme = Theme.of(context);
    final photo = _photo;

    return Scaffold(
      appBar: AppBar(title: Text(tr('Šupina Art'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: AspectRatio(
                  aspectRatio: 1 / artAspect,
                  child: photo == null
                      ? const Center(child: CircularProgressIndicator())
                      : Stack(
                          fit: StackFit.expand,
                          children: [
                            if (_bg.paper == null)
                              CustomPaint(
                                painter: _ShirtPainter(
                                  _bg.lightInk
                                      ? const Color(0xFF2B2B2E)
                                      : const Color(0xFFE9E6E1),
                                ),
                              ),
                            CustomPaint(
                              painter: ScaleArtPainter(
                                data: _data(c),
                                photo: photo,
                                style: _style,
                                background: _bg,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(tr('Štýl'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<ArtStyle>(
            segments: [
              for (final s in ArtStyle.values)
                ButtonSegment(
                  value: s,
                  label: Text(s.label),
                  icon: Icon(s.icon),
                ),
            ],
            selected: {_style},
            onSelectionChanged: (v) => setState(() => _style = v.first),
          ),
          const SizedBox(height: 20),
          Text(tr('Pozadie'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final b in ArtBackground.values)
                ChoiceChip(
                  label: Text(b.label),
                  selected: _bg == b,
                  onSelected: (_) => setState(() => _bg = b),
                ),
            ],
          ),
          if (c.photoPath case final path?) ...[
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () => _editCrop(path),
              icon: const Icon(Icons.crop),
              label: Text(tr('Upraviť výrez ryby')),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy || photo == null ? null : () => _export(c),
            icon: _busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.ios_share),
            label: Text(
              _busy ? tr('Pripravujem…') : tr('Exportovať na potlač'),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            trf(
              'PNG {0} × {1} px '
              '(15 × 18″ pri 300 DPI) – štandard na potlač tričiek a mikín. '
              'Možnosti „Na tričko“ majú priehľadné pozadie.',
              [artPrintWidth, (artPrintWidth * artAspect).round()],
            ),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: null,
            child: Text(tr('Objednať na tričko alebo mikinu · čoskoro')),
          ),
        ],
      ),
    );
  }
}

/// Farba trička pod priehľadným obrazom, aby bolo vidno výsledok.
class _ShirtPainter extends CustomPainter {
  _ShirtPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Offset.zero & size, Paint()..color = color);

  @override
  bool shouldRepaint(_ShirtPainter old) => old.color != color;
}

String _slug(String s) {
  const from = 'áäčďéěíĺľňóôŕřšťúůýž';
  const to = 'aacdeeillnoorrstuuyz';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    final c = i >= 0 ? to[i] : ch;
    b.write(RegExp(r'[a-z0-9]').hasMatch(c) ? c : '-');
  }
  return b.toString().replaceAll(RegExp('-+'), '-');
}

/// Výsledok úpravy výrezu: časť fotky (0–1) a či sa má otočiť.
typedef FishCrop = ({Rect crop, bool mirror});

/// Posunutím a priblížením sa ryba z fotky vloží do obrysu.
class FishCropScreen extends StatefulWidget {
  const FishCropScreen({
    super.key,
    required this.photoPath,
    required this.mirror,
  });
  final String photoPath;
  final bool mirror;

  @override
  State<FishCropScreen> createState() => _FishCropScreenState();
}

class _FishCropScreenState extends State<FishCropScreen> {
  final _tc = TransformationController();
  late bool _mirror = widget.mirror;
  Size? _image;
  Size _child = Size.zero;
  Size _view = Size.zero;
  bool _centered = false;

  @override
  void initState() {
    super.initState();
    imageSizeOf(imageProvider(widget.photoPath)).then((s) {
      if (mounted) setState(() => _image = s);
    });
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  void _done() {
    if (_child.isEmpty) return;
    final inv = Matrix4.inverted(_tc.value);
    final a = MatrixUtils.transformPoint(inv, Offset.zero);
    final b = MatrixUtils.transformPoint(
      inv,
      Offset(_view.width, _view.height),
    );
    var r = Rect.fromLTRB(
      a.dx / _child.width,
      a.dy / _child.height,
      b.dx / _child.width,
      b.dy / _child.height,
    );
    // Zobrazená fotka je otočená: prepočítať na súradnice originálu.
    if (_mirror) r = Rect.fromLTRB(1 - r.right, r.top, 1 - r.left, r.bottom);
    Navigator.pop<FishCrop>(context, (crop: r, mirror: _mirror));
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(tr('Výrez ryby')),
        actions: [
          TextButton(
            onPressed: image == null ? null : _done,
            child: Text(tr('Hotovo')),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              tr(
                'Posuň a priblíž fotku tak, aby ryba vyplnila obrys. '
                'Hlava má byť vpravo.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
          ),
          Expanded(
            child: Center(
              child: image == null
                  ? const CircularProgressIndicator()
                  : AspectRatio(
                      aspectRatio: fishFrameAspect,
                      child: LayoutBuilder(
                        builder: (context, box) {
                          _view = box.biggest;
                          var cw = _view.width;
                          var ch = cw * image.height / image.width;
                          if (ch < _view.height) {
                            ch = _view.height;
                            cw = ch * image.width / image.height;
                          }
                          _child = Size(cw, ch);
                          if (!_centered) {
                            _centered = true;
                            _tc.value = Matrix4.translationValues(
                              -(cw - _view.width) / 2,
                              -(ch - _view.height) / 2,
                              0,
                            );
                          }
                          return ClipRect(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                InteractiveViewer(
                                  transformationController: _tc,
                                  constrained: false,
                                  minScale: 1,
                                  maxScale: 8,
                                  child: Transform.flip(
                                    flipX: _mirror,
                                    child: SizedBox(
                                      width: cw,
                                      height: ch,
                                      child: photoImage(
                                        widget.photoPath,
                                        fit: BoxFit.fill,
                                      ),
                                    ),
                                  ),
                                ),
                                const IgnorePointer(
                                  child: CustomPaint(
                                    painter: _OutlinePainter(),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
              onPressed: () => setState(() => _mirror = !_mirror),
              icon: const Icon(Icons.flip),
              label: Text(tr('Otočiť fotku')),
            ),
          ),
        ],
      ),
    );
  }
}

class _OutlinePainter extends CustomPainter {
  const _OutlinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final m = Matrix4.identity()..scaleByDouble(size.width, size.height, 1, 1);
    final fish = unitFishPath().transform(m.storage);
    canvas
      ..drawPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRect(Offset.zero & size),
          fish,
        ),
        Paint()..color = Colors.black54,
      )
      ..drawPath(
        fish,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white,
      );
  }

  @override
  bool shouldRepaint(_OutlinePainter old) => false;
}
