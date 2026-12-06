import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import '../tool/brand_assets.dart';

/// Vyrobí PNG ikony: RENDER_ASSETS=1 flutter test test/brand_assets_test.dart
void main() {
  final out = Platform.environment['RENDER_ASSETS_DIR'] ?? 'build/brand';
  test('vyrob obrázky značky', () async {
    Directory(out).createSync(recursive: true);
    Future<void> save(String name, void Function(ui.Canvas) draw) async {
      final rec = ui.PictureRecorder();
      draw(ui.Canvas(rec));
      final img = await rec.endRecording().toImage(1024, 1024);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    await save('icon', (c) {
      paintIconBackground(c, 1024);
      paintFishMark(c, 1024);
    });
    // Adaptívna ikona Androidu: popredie v bezpečnej zóne (66 %).
    await save('foreground', (c) => paintFishMark(c, 1024, scale: 0.56));
    await save('splash', (c) => paintFishMark(c, 1024, scale: 0.9));
  }, skip: Platform.environment['RENDER_ASSETS'] == null);
}
