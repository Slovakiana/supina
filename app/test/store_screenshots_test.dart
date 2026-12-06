import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supina/data/mock_repository.dart';
import 'package:supina/main.dart';
import 'package:supina/screens/catch_screen.dart';
import 'package:supina/screens/fish_screen.dart';
import 'package:supina/screens/notifications_screen.dart';

/// Obrázky obrazoviek pre Google Play a App Store (ukážkové dáta):
///   SCREENSHOTS=1 flutter test test/store_screenshots_test.dart
/// Uloží ich do build/screenshots (1080 × 2340).
void main() {
  final run = Platform.environment['SCREENSHOTS'] != null;
  final out = Platform.environment['SCREENSHOTS_DIR'] ?? 'build/screenshots';
  final fonts =
      '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}'
      '/bin/cache/artifacts/material_fonts';

  Future<void> loadFonts() async {
    final roboto = FontLoader('Roboto');
    for (final w in ['Regular', 'Medium', 'Bold', 'Black', 'Light']) {
      roboto.addFont(
        File('$fonts/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView),
      );
    }
    await roboto.load();
    await (FontLoader('MaterialIcons')..addFont(
          File('$fonts/MaterialIcons-Regular.otf')
              .readAsBytes()
              .then(ByteData.sublistView),
        ))
        .load();
  }

  testWidgets('obrázky pre obchody', (tester) async {
    await initializeDateFormatting('sk');
    debugDisableShadows = false; // testy kreslia namiesto tieňov čierny okraj
    addTearDown(() => debugDisableShadows = true);
    await tester.runAsync(loadFonts);
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Directory(out).createSync(recursive: true);
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: SupinaApp(repo: repo),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> shot(String name) async {
      await tester.pumpAndSettle();
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final pngs = await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 3);
        Future<Uint8List> png(ui.Image i) async =>
            (await i.toByteData(format: ui.ImageByteFormat.png))!.buffer
                .asUint8List();
        final framed = _withCaption(img, _captions[name]!);
        return (await png(img), await png(framed));
      });
      File('$out/$name.png').writeAsBytesSync(pngs!.$1);
      // Verzia s popiskom: v obchode pôsobí lepšie než holá obrazovka.
      File('$out/popis/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(pngs.$2);
    }

    Future<void> tap(Finder f) async {
      await tester.tap(f.first);
      await tester.pumpAndSettle();
    }

    Future<void> push(Widget screen) async {
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(MaterialPageRoute<void>(builder: (_) => screen));
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
    }

    await tap(find.text('Sezóna'));
    await shot('1_sezona');
    await tap(find.text('Úlovky'));
    await shot('2_ulovky');
    await push(const FishScreen(fishId: 'f1'));
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -500),
    );
    await shot('3_ryba');
    await back();
    await push(const NotificationsScreen());
    await shot('4_upozornenia');
    await back();
    await push(const CatchScreen(catchId: 'c2'));
    await shot('5_ulovok');
    await back();
    await tap(find.text('Revíry'));
    await shot('6_reviry');
  }, skip: !run);
}

/// Popisky k obrázkom pre obchody (krátke, čo rybár získa).
const _captions = {
  '1_sezona': 'Tvoja sezóna\nna jednom mieste',
  '2_ulovky': 'Pozri, čo chytili\nostatní na tvojej vode',
  '3_ryba': 'Každá ryba má meno\na svoj príbeh rastu',
  '4_upozornenia': 'Dozvieš sa, keď niekto\nchytí tvoju rybu',
  '5_ulovok': 'Spozná rybu\npodľa vzoru šupín',
  '6_reviry': 'Rebríčky a rekordy\ntvojho revíru',
};

/// Obrazovka zmenšená do rámčeka s popiskom hore (1080 × 2340).
ui.Image _withCaption(ui.Image screen, String caption) {
  const w = 1080.0, h = 2340.0;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, const Offset(0, h), [
        const Color(0xFF0B1F1B),
        const Color(0xFF14453C),
      ]),
  );
  final tp = TextPainter(
    text: TextSpan(
      text: caption,
      style: const TextStyle(
        fontFamily: 'Roboto',
        fontSize: 78,
        fontWeight: FontWeight.w900,
        color: Colors.white,
        height: 1.15,
      ),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: w - 120);
  tp.paint(c, Offset((w - tp.width) / 2, 150));
  const scale = 0.74;
  final sw = screen.width * scale, sh = screen.height * scale;
  final dst = Rect.fromLTWH((w - sw) / 2, h - sh - 70, sw, sh);
  final r = RRect.fromRectAndRadius(dst, const Radius.circular(48));
  c.drawRRect(r.inflate(14), Paint()..color = const Color(0xFF000000));
  c.save();
  c.clipRRect(r);
  c.drawImageRect(
    screen,
    Rect.fromLTWH(0, 0, screen.width.toDouble(), screen.height.toDouble()),
    dst,
    Paint()..filterQuality = FilterQuality.high,
  );
  c.restore();
  return rec.endRecording().toImageSync(w.toInt(), h.toInt());
}
