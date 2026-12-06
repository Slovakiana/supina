import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/fish_shape.dart';

import '../models.dart';
import '../l10n.dart';

/// Výsledok fotenia: cesta k fotke a bok ryby.
class CapturedPhoto {
  const CapturedPhoto(this.path, this.side);
  final String path;
  final FishSide side;
}

/// Fotoaparát s obrysom ryby. Rybár zarovná rybu do obrysu; smer hlavy
/// určuje bok (ľavý bok = hlava vľavo).
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, this.initialSide = FishSide.left});
  final FishSide initialSide;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  String? _error;
  bool _taking = false;
  late FishSide _side = widget.initialSide;
  FlashMode _flash = FlashMode.off;

  /// Rybár zakázal foťák: ponúknuť nastavenia telefónu.
  bool _denied = false;

  /// Nočný režim: červené ovládanie, neoslepí oči ani parťákov.
  bool _night = false;

  /// Samospúšť v sekundách (0 = hneď) a zostávajúce odpočítavanie.
  int _delay = 0;
  int? _countdown;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  /// Foťák sa práve spúšťa (návrat do appky nespustí druhý).
  bool _starting = false;

  Future<void> _init() async {
    if (_starting) return;
    _starting = true;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() => _error = tr('Telefón nemá dostupný fotoaparát.'));
        return;
      }
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        back,
        ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      await controller.setFlashMode(_flash);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
    } on CameraException catch (e) {
      _denied = e.code.contains('Access');
      setState(
        () => _error = e.code.contains('Access')
            ? tr(
                'Appka nemá povolenie používať fotoaparát. '
                'Povoľ ho v nastaveniach telefónu.',
              )
            : trf('Fotoaparát sa nepodarilo spustiť ({0}).', [e.code]),
      );
    } on Exception catch (e) {
      if (mounted) {
        setState(
          () => _error = trf('Fotoaparát sa nepodarilo spustiť ({0}).', [e]),
        );
      }
    } finally {
      _starting = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (state == AppLifecycleState.inactive) {
      // Systém si foťák berie (lišta upozornení, hovor): uvoľni ho.
      if (c == null || !c.value.isInitialized) return;
      _controller = null;
      c.dispose();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed && c == null && !_starting) {
      // Aj po návrate z nastavení, kde rybár foťák povolil.
      setState(() {
        _error = null;
        _denied = false;
      });
      _init();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  /// Spúšť: hneď, alebo po odpočítaní (ruky držia rybu).
  void _shoot() {
    if (_countdown != null) {
      // Druhé stlačenie odpočítavanie zruší.
      _timer?.cancel();
      setState(() => _countdown = null);
      return;
    }
    if (_delay == 0) {
      _take();
      return;
    }
    setState(() => _countdown = _delay);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      final left = (_countdown ?? 1) - 1;
      if (left <= 0) {
        t.cancel();
        setState(() => _countdown = null);
        _take();
      } else {
        HapticFeedback.selectionClick();
        setState(() => _countdown = left);
      }
    });
  }

  /// Tlačidlá hlasitosti fungujú ako spúšť (mokré ruky, rukavice).
  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final volume =
        e.logicalKey == LogicalKeyboardKey.audioVolumeUp ||
        e.logicalKey == LogicalKeyboardKey.audioVolumeDown;
    if (!volume) return KeyEventResult.ignored;
    if (e is KeyDownEvent) _shoot();
    return KeyEventResult.handled;
  }

  Future<void> _take() async {
    final c = _controller;
    if (c == null || _taking) return;
    setState(() => _taking = true);
    try {
      final file = await c.takePicture();
      if (mounted) Navigator.pop(context, CapturedPhoto(file.path, _side));
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() => _taking = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(trf('Fotku sa nepodarilo urobiť ({0}).', [e.code])),
        ),
      );
    }
  }

  Future<void> _toggleFlash() async {
    final next = _flash == FlashMode.off ? FlashMode.torch : FlashMode.off;
    await _controller?.setFlashMode(next);
    setState(() => _flash = next);
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final ink = _night ? nightRed : Colors.white;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: ink,
          title: Text(tr('Odfoť rybu')),
          actions: [
            IconButton(
              tooltip: _night ? tr('Vypnúť nočný režim') : tr('Nočný režim'),
              isSelected: _night,
              icon: const Icon(Icons.dark_mode_outlined),
              selectedIcon: const Icon(Icons.dark_mode),
              onPressed: () => setState(() => _night = !_night),
            ),
            IconButton(
              tooltip: _delay == 0
                  ? tr('Samospúšť')
                  : trf('Samospúšť {0} s', [_delay]),
              icon: Icon(switch (_delay) {
                3 => Icons.timer_3,
                10 => Icons.timer_10,
                _ => Icons.timer_off_outlined,
              }),
              onPressed: () => setState(
                () => _delay = switch (_delay) {
                  0 => 3,
                  3 => 10,
                  _ => 0,
                },
              ),
            ),
            if (c != null)
              IconButton(
                tooltip: tr('Svetlo'),
                icon: Icon(
                  _flash == FlashMode.off ? Icons.flash_off : Icons.flash_on,
                ),
                onPressed: _toggleFlash,
              ),
          ],
        ),
        body: _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _error!,
                        style: const TextStyle(color: Colors.white),
                        textAlign: TextAlign.center,
                      ),
                      if (_denied) ...[
                        const SizedBox(height: 16),
                        FilledButton.tonal(
                          onPressed: () => Geolocator.openAppSettings(),
                          child: Text(tr('Otvoriť nastavenia')),
                        ),
                      ],
                    ],
                  ),
                ),
              )
            : c == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Expanded(
                    child: Center(
                      child: CameraPreview(
                        c,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            FishFrameOverlay(
                              headLeft: _side == FishSide.left,
                              color: ink,
                            ),
                            if (_countdown case final n?)
                              Center(
                                child: Text(
                                  '$n',
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 120,
                                    fontWeight: FontWeight.w300,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _Controls(
                    side: _side,
                    taking: _taking,
                    counting: _countdown != null,
                    ink: ink,
                    sideLight: _night || _flash != FlashMode.off,
                    onSide: (s) => setState(() => _side = s),
                    onShoot: _shoot,
                  ),
                ],
              ),
      ),
    );
  }
}

/// Tlmená červená pre nočný režim (nezničí videnie v tme).
const nightRed = Color(0xFFD32F2F);

class _Controls extends StatelessWidget {
  const _Controls({
    required this.side,
    required this.taking,
    required this.counting,
    required this.ink,
    required this.sideLight,
    required this.onSide,
    required this.onShoot,
  });
  final FishSide side;
  final bool taking;
  final bool counting;
  final Color ink;

  /// Svieti sa (noc alebo svetlo): poradiť svietiť z boku.
  final bool sideLight;
  final ValueChanged<FishSide> onSide;
  final VoidCallback onShoot;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              sideLight
                  ? tr(
                      'Čelovku drž z boku, nie pri telefóne: šupiny potom '
                      'neodrážajú a vzor je lepšie vidieť.',
                    )
                  : tr(
                      'Zarovnaj celú rybu do obrysu, foť kolmo zboku.\n'
                      'Spúšť je aj na tlačidle hlasitosti.',
                    ),
              textAlign: TextAlign.center,
              style: TextStyle(color: ink.withValues(alpha: 0.75)),
            ),
            const SizedBox(height: 12),
            SegmentedButton<FishSide>(
              style: SegmentedButton.styleFrom(
                foregroundColor: ink,
                selectedForegroundColor: Colors.black,
                selectedBackgroundColor: ink,
                side: BorderSide(color: ink.withValues(alpha: 0.5)),
              ),
              segments: [
                ButtonSegment(
                  value: FishSide.left,
                  label: Text(tr('Ľavý bok')),
                  icon: Icon(Icons.west),
                ),
                ButtonSegment(
                  value: FishSide.right,
                  label: Text(tr('Pravý bok')),
                  icon: Icon(Icons.east),
                ),
              ],
              selected: {side},
              onSelectionChanged: (v) => onSide(v.first),
            ),
            const SizedBox(height: 16),
            SizedBox.square(
              dimension: 76,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  shape: const CircleBorder(),
                  backgroundColor: ink,
                  foregroundColor: Colors.black,
                ),
                onPressed: taking ? null : onShoot,
                child: taking
                    ? const CircularProgressIndicator()
                    : Icon(
                        counting ? Icons.close : Icons.camera_alt,
                        size: 32,
                        semanticLabel: counting ? tr('Zrušiť') : tr('Odfotiť'),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Polopriehľadná maska s obrysom ryby uprostred náhľadu.
class FishFrameOverlay extends StatelessWidget {
  const FishFrameOverlay({
    super.key,
    required this.headLeft,
    this.color = Colors.white,
  });
  final bool headLeft;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _FishFramePainter(headLeft, color),
    size: Size.infinite,
  );
}

class _FishFramePainter extends CustomPainter {
  _FishFramePainter(this.headLeft, this.color);
  final bool headLeft;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Rám s pomerom strán 2.4 : 1, najviac 92 % šírky a 70 % výšky.
    var w = size.width * 0.92;
    var h = w / 2.4;
    if (h > size.height * 0.7) {
      h = size.height * 0.7;
      w = h * 2.4;
    }
    final left = (size.width - w) / 2;
    final top = (size.height - h) / 2;

    final m = Matrix4.identity();
    if (headLeft) {
      m
        ..translateByDouble(left + w, top, 0, 1)
        ..scaleByDouble(-w, h, 1, 1);
    } else {
      m
        ..translateByDouble(left, top, 0, 1)
        ..scaleByDouble(w, h, 1, 1);
    }
    final fish = unitFishPath().transform(m.storage);

    final mask = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      fish,
    );
    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );
    canvas.drawPath(
      fish,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    // Oko ukazuje smer hlavy.
    final eyeX = headLeft ? left + w * 0.14 : left + w * 0.86;
    canvas.drawCircle(
      Offset(eyeX, top + h * 0.42),
      h * 0.035,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_FishFramePainter old) =>
      old.headLeft != headLeft || old.color != color;
}
