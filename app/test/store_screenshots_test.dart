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
      final png = await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 3);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      File('$out/$name.png').writeAsBytesSync(png!);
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
