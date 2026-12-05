import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() => _error = 'Telefón nemá dostupný fotoaparát.');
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
      setState(
        () => _error = e.code.contains('Access')
            ? 'Appka nemá povolenie používať fotoaparát. '
                  'Povoľ ho v nastaveniach telefónu.'
            : 'Fotoaparát sa nepodarilo spustiť (${e.code}).',
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      _controller = null;
      c.dispose();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed) {
      _init();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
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
        SnackBar(content: Text('Fotku sa nepodarilo urobiť (${e.code}).')),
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
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Odfoť rybu'),
        actions: [
          if (c != null)
            IconButton(
              tooltip: 'Svetlo',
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
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.white),
                  textAlign: TextAlign.center,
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
                      child: FishFrameOverlay(headLeft: _side == FishSide.left),
                    ),
                  ),
                ),
                _Controls(
                  side: _side,
                  taking: _taking,
                  onSide: (s) => setState(() => _side = s),
                  onShoot: _take,
                ),
              ],
            ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.side,
    required this.taking,
    required this.onSide,
    required this.onShoot,
  });
  final FishSide side;
  final bool taking;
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
            const Text(
              'Zarovnaj celú rybu do obrysu, foť kolmo zboku.\n'
              'Pre veľkú rybu otoč telefón na šírku.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 12),
            SegmentedButton<FishSide>(
              style: SegmentedButton.styleFrom(
                foregroundColor: Colors.white,
                selectedForegroundColor: Colors.black,
                selectedBackgroundColor: Colors.white,
              ),
              segments: const [
                ButtonSegment(
                  value: FishSide.left,
                  label: Text('Ľavý bok'),
                  icon: Icon(Icons.west),
                ),
                ButtonSegment(
                  value: FishSide.right,
                  label: Text('Pravý bok'),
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
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                ),
                onPressed: taking ? null : onShoot,
                child: taking
                    ? const CircularProgressIndicator()
                    : const Icon(Icons.camera_alt, size: 32),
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
  const FishFrameOverlay({super.key, required this.headLeft});
  final bool headLeft;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _FishFramePainter(headLeft), size: Size.infinite);
}

class _FishFramePainter extends CustomPainter {
  _FishFramePainter(this.headLeft);
  final bool headLeft;

  /// Obrys ryby s hlavou vpravo v jednotkovom štvorci (0–1).
  static Path _unitFish() => Path()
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
    final fish = _unitFish().transform(m.storage);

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
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    // Oko ukazuje smer hlavy.
    final eyeX = headLeft ? left + w * 0.14 : left + w * 0.86;
    canvas.drawCircle(
      Offset(eyeX, top + h * 0.42),
      h * 0.035,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_FishFramePainter old) => old.headLeft != headLeft;
}
