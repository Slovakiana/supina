import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supina/data/mock_repository.dart';
import 'package:supina/l10n.dart';
import 'package:supina/l10n_cs.dart';
import 'package:supina/main.dart';

/// Texty, ktoré sú v češtine rovnaké ako v slovenčine.
const _sameInCzech = {
  'VÁHA',
  'Nov',
  'klesá',
  'Šupina Art – obraz na tričko',
  'Moje úlovky',
  'Pozvi parťáka',
  'Nikoho nemáš zablokovaného',
  ' (asi {0} za rok).',
  'včera',
  'ŠUPINA  ·  {0}',
  'Galéria',
  'Access',
  'Hotovo',
  'Šupina Art',
  'Profil',
  'Sezóna',
  'Revíry',
  'Úlovky',
  'Úlovok',
  'Heslo',
  'Ryby',
  'Účet',
  'Jazyk',
  'Boilie',
  'Pop-up',
  'Wafter',
  'Pelety',
  'Method feeder',
  'Ronnie rig',
  'Hair rig',
  'Zig rig',
  'Nástraha',
  'Montáž',
  'Poznámka',
  'Váha',
  'Komentáre',
  'NOVÁ RYBA',
  'REKORD SEZÓNY',
  'Nová ryba!',
  'Nová ryba?',
  'To je ona',
  'Zablokovať',
  'Odblokovať',
  'Upozornenia',
  'Nový revír',
  'Nová ryba {0}',
  'Pravý bok',
  'revír',
  'fotku',
  ' a ',
  'Sezóna {0}',
  'úlovok',
  'úlovky',
  '1 úlovok',
  '{0} úlovky',
  'Obec / lokalita',
  'Podmienky',
  'Iné',
  '{0} chytil {1}!',
  'Chytil {0}',
  'Ošetrená',
  'Mimo vody {0}',
  'Ďalšie',
  'Štýl',
  'Svetlo',
  'Revír a druh',
  'Nástraha, montáž, hĺbka, poznámka',
  'Nový úlovok',
  'Je vo vode',
  'Chytená {0}× · {1}',
  'CHYTENÁ {0}×',
  'Zablokovať {0}',
  'Zablokovať {0}?',
  '{0} je zablokovaný.',
  'Fotky ({0})',
  'Kandidát {0} z {1} · potiahni pre ďalšieho',
  'Šupina Art – {0}',
  'Vyber revír',
  'Platné od {0}',
  'Pozadie',
  'Tvoj úlovok',
};

void main() {
  test('každý text v kóde má český preklad', () {
    final lit = RegExp(r"'(?:[^'\\\n]|\\.)*'");
    final call = RegExp(r"\btrf?\(\s*((?:'(?:[^'\\\n]|\\.)*'\s*)+)");
    final missing = <String>{};
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      for (final m in call.allMatches(f.readAsStringSync())) {
        final key = lit
            .allMatches(m.group(1)!)
            .map((x) => x.group(0)!.substring(1, x.group(0)!.length - 1))
            .join()
            .replaceAll(r'\n', '\n')
            .replaceAll(r"\'", "'");
        if (!csTexts.containsKey(key) && !_sameInCzech.contains(key)) {
          missing.add(key);
        }
      }
    }
    expect(missing, isEmpty, reason: 'Chýba preklad v lib/l10n_cs.dart');
  });

  test('preklad zachová zástupné symboly', () {
    for (final e in csTexts.entries) {
      for (var i = 0; i < 6; i++) {
        expect(e.value.contains('{$i}'), e.key.contains('{$i}'), reason: e.key);
      }
    }
  });

  testWidgets('appka po česky', (tester) async {
    await initializeDateFormatting('cs');
    setAppLang(AppLang.cs);
    addTearDown(() => setAppLang(AppLang.sk));
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    await tester.pumpWidget(SupinaApp(repo: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sezóna'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Největší ryba sezóny'), findsOneWidget);
    expect(find.text('různých ryb'), findsOneWidget);
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nastavení'));
    await tester.pumpAndSettle();
    expect(find.text('Zásady ochrany soukromí'), findsOneWidget);
    expect(find.text('Čeština'), findsOneWidget);
  });
}
