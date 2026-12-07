import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supina/data/mock_repository.dart';
import 'package:supina/data/stats.dart';
import 'package:supina/main.dart';
import 'package:supina/models.dart';
import 'package:supina/app_scope.dart';
import 'package:supina/screens/add_catch_screen.dart';
import 'package:supina/screens/catch_screen.dart';
import 'package:supina/widgets/feed_card.dart';
import 'package:supina/widgets/pending.dart';

/// Zvislý posúvač aktuálnej obrazovky (nie vodorovný rad čipov).
final vertical = find.byWidgetPredicate(
  (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
);

/// Posúva viditeľnú obrazovku, kým sa [f] neobjaví (zoznamy sa stavajú
/// lenivo, takže položka mimo obrazovky ešte neexistuje).
Future<void> scrollTo(WidgetTester t, Finder f) async {
  for (var i = 0; i < 30 && f.evaluate().isEmpty; i++) {
    await t.drag(vertical.hitTestable().first, const Offset(0, -300));
    await t.pumpAndSettle();
  }
  await t.ensureVisible(f.first);
  await t.pumpAndSettle();
}

/// Tlačidlo „Komentáre“ na karte vo feede, ktorá patrí rybe [fishName].
Finder commentsOf(String fishName) => find.descendant(
  of: find.ancestor(of: find.text(fishName), matching: find.byType(FeedCard)),
  matching: find.byTooltip('Komentáre'),
);

void main() {
  setUpAll(() => initializeDateFormatting('sk'));

  testWidgets('prihlásenie zobrazí feed a profil ryby', (tester) async {
    await tester.pumpWidget(SupinaApp(repo: MockRepository()));
    expect(find.text('Šupina'), findsOneWidget);

    final fields = find.byType(EditableText);
    await tester.enterText(fields.at(0), 'jozef@example.com');
    await tester.enterText(fields.at(1), 'tajneheslo');
    await tester.tap(find.text('Prihlásiť'));
    await tester.pumpAndSettle();
    expect(find.byType(FeedCard), findsWidgets);

    // Feed → profil ryby (ťuk na meno ryby na karte).
    await scrollTo(tester, find.text('Matilda'));
    await tester.tap(find.text('Matilda').first);
    await tester.pumpAndSettle();
    expect(find.text('Pomenoval Jozef'), findsOneWidget);
    await scrollTo(tester, find.text('História úlovkov'));
    expect(find.text('História úlovkov'), findsOneWidget);
  });

  test('nová ryba a opakovaný úlovok sa zapíšu k tej istej rybe', () async {
    final repo = MockRepository();
    await repo.signUp(
      email: 'anna@example.com',
      password: 'heslo123',
      name: 'Anna',
    );
    final water = await repo.addWater(
      name: 'Nový revír',
      type: WaterType.union,
    );
    final fish = await repo.addNewFish(
      name: 'Bublina',
      species: 'Amur',
      waterId: water.id,
      side: FishSide.left,
      photoPath: '/tmp/a.jpg',
      weightKg: 9.5,
    );
    expect(fish.namedById, repo.currentAngler!.id);

    final matches = await repo.findMatches(
      photoPath: '/tmp/b.jpg',
      waterId: water.id,
      species: 'Amur',
      side: FishSide.left,
    );
    expect(matches.model, 'demo');
    expect(matches.candidates.map((m) => m.fish.id), contains(fish.id));

    await repo.addCatch(
      fishId: fish.id,
      side: FishSide.left,
      photoPath: '/tmp/b.jpg',
    );
    expect(repo.catchesOfFish(fish.id), hasLength(2));
  });

  test('lajky, komentáre a zmazanie úlovku', () async {
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    expect(repo.likeCount('c1'), 0);
    await repo.toggleLike('c1');
    expect(repo.isLikedByMe('c1'), isTrue);
    expect(repo.likeCount('c1'), 1);
    await repo.toggleLike('c1');
    expect(repo.likeCount('c1'), 0);

    final k = await repo.addComment('c1', 'Pekný kapor!');
    expect(repo.commentCount('c1'), 1);
    expect(await repo.loadComments('c1'), hasLength(1));
    await repo.deleteComment(k);
    expect(repo.commentCount('c1'), 0);

    // Cudzí úlovok (c1 je Jozefov) zmazať nejde.
    expect(() => repo.deleteCatch('c1'), throwsStateError);
    // Jazveca chytil aj Marek: po zmazaní Petrovho úlovku ryba ostane.
    await repo.deleteCatch('c3');
    expect(repo.catchById('c3'), isNull);
    expect(repo.maybeFish('f2'), isNotNull);
    // Úlovok novej ryby, ktorú nikto iný nechytil: zmizne aj ryba.
    final f = await repo.addNewFish(
      name: 'Samotár',
      species: 'Amur',
      waterId: 'w1',
      side: FishSide.left,
      photoPath: '/tmp/x.jpg',
    );
    await repo.deleteCatch(repo.catchesOfFish(f.id).single.id);
    expect(repo.maybeFish(f.id), isNull);
  });

  test('štatistiky a rebríček', () async {
    final repo = MockRepository();
    final s = anglerStats(repo, 'a2');
    expect(s.catches, 2);
    expect(s.distinctFish, 2);
    expect(s.namedFish, 1);
    expect(s.record!.weightKg, 15.8);

    final board = waterLeaderboard(repo, 'w1');
    expect(board.totalCatches, 4);
    expect(board.heaviest.first.weightKg, 15.8); // Matildin rekord
    expect(board.heaviest, hasLength(2)); // každá ryba raz
    expect(board.topAnglers.first.angler.name, 'Peter');
    expect(
      board.mostCaught.map((x) => x.fish.name),
      containsAll(['Matilda', 'Jazvec']),
    );
  });

  testWidgets('detail úlovku: lajk a komentár', (tester) async {
    final repo = MockRepository();
    await repo.signIn(email: 'marek@example.com', password: 'x');
    await tester.pumpWidget(SupinaApp(repo: repo));
    await tester.pumpAndSettle();

    await scrollTo(tester, commentsOf('Zelený blesk'));
    await tester.tap(commentsOf('Zelený blesk').first);
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Zatiaľ bez komentárov. Napíš prvý!'));

    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Krásny amur');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.text('Krásny amur'), findsOneWidget);
    // Vlastný úlovok sa dá upraviť a zmazať (menu).
    await tester.tap(find.byTooltip('Ďalšie'));
    await tester.pumpAndSettle();
    expect(find.text('Zmazať úlovok'), findsOneWidget);
    await tester.tap(find.text('Upraviť úlovok'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Nástraha'),
      'Tigrí orech',
    );
    await tester.tap(find.text('Uložiť'));
    await tester.pumpAndSettle();
    expect(find.text('Tigrí orech'), findsOneWidget);
  });

  testWidgets('cudzí úlovok: nahlásenie a zablokovanie rybára', (tester) async {
    final repo = MockRepository();
    await repo.signIn(email: 'jozef@example.com', password: 'x');
    final other = repo.feed.firstWhere(
      (c) => c.anglerId != repo.currentAngler!.id,
    );
    final before = repo.feed.length;
    await tester.pumpWidget(
      AppScope(
        repo: repo,
        child: MaterialApp(home: CatchScreen(catchId: other.id)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ďalšie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nahlásiť úlovok'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spam alebo reklama'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Nahlásiť'));
    await tester.pumpAndSettle();
    expect(repo.reports.single, contains('Spam'));

    await tester.tap(find.byTooltip('Ďalšie'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Zablokovať'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Zablokovať'));
    await tester.pumpAndSettle();
    expect(repo.isBlocked(other.anglerId), isTrue);
    expect(repo.feed.length, lessThan(before));
    expect(repo.feed.any((c) => c.anglerId == other.anglerId), isFalse);
  });

  testWidgets('moja sezóna a štatistiky', (tester) async {
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    final me = repo.currentAngler!.id;
    final year = repo.catchesOfAngler(me).first.caughtAt.year;
    final s = seasonStats(repo, me, year);
    expect(s.catches, isNotEmpty);
    expect(s.nextClub, greaterThan(s.personalBest!.weightKg!));

    await tester.pumpWidget(SupinaApp(repo: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sezóna'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Osobný rekord'), findsOneWidget);
    await scrollTo(tester, find.text('Pozvi parťáka'));
    expect(find.text('Pozvi parťáka'), findsOneWidget);
  });

  testWidgets('rebríček revíru a profil rybára', (tester) async {
    final repo = MockRepository();
    await repo.signIn(email: 'jozef@example.com', password: 'x');
    await tester.pumpWidget(SupinaApp(repo: repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Revíry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaprové jazero Pohoda'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rebríček'));
    await tester.pumpAndSettle();
    expect(find.text('Najťažšie ryby'), findsOneWidget);
    expect(find.text('Matilda · 15,8 kg'), findsOneWidget);

    await tester.tap(find.text('Peter').first);
    await tester.pumpAndSettle();
    expect(find.text('Osobný rekord: 15,8 kg'), findsOneWidget);
  });

  testWidgets('obrazovky sa zmestia na telefón', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    await tester.pumpWidget(SupinaApp(repo: repo));
    await tester.pumpAndSettle();

    Future<void> open(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await scrollTo(tester, commentsOf('Matilda'));
    await open(commentsOf('Matilda').first); // detail úlovku
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Matilda'));
    await open(find.text('Matilda').first); // ryba + graf
    await scrollTo(tester, find.text('Ako rastie'));
    await scrollTo(tester, find.textContaining('Od prvého merania'));
    // Matilda: 14,2 kg pred 400 dňami, 15,8 kg pred 120 dňami.
    expect(find.textContaining('+1,6 kg za 280 dní'), findsOneWidget);
    await tester.ensureVisible(find.text('Dĺžka'));
    await tester.pumpAndSettle();
    await open(find.text('Dĺžka'));
    expect(find.textContaining('+2 cm'), findsOneWidget);
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();
    await open(find.text('Profil'));
    await open(find.byIcon(Icons.edit)); // úprava profilu
    expect(find.text('Upraviť profil'), findsOneWidget);
    await open(find.text('Zrušiť'));
    await open(find.text('Úlovky'));
    // Nový úlovok: hlavné tlačidlo rovno otvorí foťák. Stopky „mimo vody“
    // bežia, preto pump namiesto pumpAndSettle.
    await tester.tap(find.text('Úlovok'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Odfoť rybu'), findsOneWidget);
    await tester.tap(find.byType(BackButton).last);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Rozpoznať rybu'), findsOneWidget);
    expect(find.textContaining('Mimo vody'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox()); // zastaví stopky
  });

  testWidgets('Šupina Art: náhľad, štýly a pozadia', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    await repo.signIn(email: 'jozef@example.com', password: 'x');
    await tester.pumpWidget(SupinaApp(repo: repo));
    await tester.pumpAndSettle();

    await scrollTo(tester, find.text('Matilda'));
    await tester.tap(find.text('Matilda').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Šupina Art – obraz na tričko'));
    await tester.pumpAndSettle();
    expect(find.text('Šupina Art'), findsOneWidget);
    expect(find.text('Exportovať na potlač'), findsOneWidget);

    for (final style in ['Raster', 'Rytina', 'Šupiny']) {
      await tester.tap(find.text(style));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Na tmavé tričko'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('mozog: nová ryba, najbližšie ryby a výpadok', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    final ref = repo.feed.first;
    final fish = repo.fishById(ref.fishId);
    final draft = CatchDraft(
      photoPath: '/tmp/novy_ulovok.jpg',
      waterId: fish.waterId,
      species: fish.species,
      side: ref.side,
    );
    Widget screen(MatchResult r) => AppScope(
      repo: repo,
      child: MaterialApp(
        home: MatchScreen(draft: draft, result: r),
      ),
    );

    // Mozog: nová ryba, ale rybár si môže pozrieť najbližšie.
    await tester.pumpWidget(
      screen(
        MatchResult(
          candidates: [
            MatchCandidate(fish: fish, score: 0.2, points: 4, catchId: ref.id),
          ],
          brainSaidNew: true,
          model: 'supina-brain-0.2.0',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nová ryba?'), findsWidgets);
    expect(
      find.text('Porovnaj vzor šupín na fotkách a rozhodni sám.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Ukáž najbližšie ryby'));
    await tester.pumpAndSettle();
    expect(find.textContaining('4 bodov šupín'), findsOneWidget);
    expect(find.text('To je ona'), findsOneWidget);

    // Výpadok mozgu: ručný výber zo všetkých rýb revíru.
    await tester.pumpWidget(
      screen(
        MatchResult(
          candidates: repo.manualCandidates(fish.waterId, fish.species),
          brainSaidNew: false,
          model: 'offline',
          problem: 'Mozog Šupiny je nedostupný.',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mozog Šupiny je nedostupný.'), findsOneWidget);
    expect(find.textContaining('vyber ručne'), findsWidgets);
  });

  testWidgets('nastavenia: zmazanie účtu', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    final me = repo.currentAngler!.id;
    await tester.pumpWidget(SupinaApp(repo: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nastavenia'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zásady ochrany súkromia'));
    await tester.pumpAndSettle();
    expect(find.text('Poloha'), findsOneWidget);
    await tester.tap(find.byType(BackButton).last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Zmazať účet'));
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Zmazať účet');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'zmazať');
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(repo.currentAngler, isNull);
    expect(repo.catchesOfAngler(me), isEmpty);
  });
  testWidgets('bez signálu: úlovok počká v telefóne', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    final ref = repo.feed.first;
    final fish = repo.fishById(ref.fishId);
    final before = repo.catchesOfFish(fish.id).length;
    final when = DateTime(2026, 6, 1, 5, 30);
    final draft = CatchDraft(
      photoPath: '/tmp/bez_signalu.jpg',
      waterId: fish.waterId,
      species: fish.species,
      side: ref.side,
      weightKg: 12.5,
      caughtAt: when,
    );
    repo.simulateOffline = true;
    await tester.pumpWidget(
      AppScope(
        repo: repo,
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const OfflineBanner(),
                Expanded(
                  child: Builder(
                    builder: (context) => TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => MatchScreen(
                            draft: draft,
                            result: MatchResult(
                              candidates: [
                                MatchCandidate(fish: fish, score: 0.9),
                              ],
                              brainSaidNew: false,
                              model: 'demo',
                            ),
                          ),
                        ),
                      ),
                      child: const Text('otvor'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('otvor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('To je ona').first);
    await tester.pumpAndSettle();

    expect(repo.pending, hasLength(1));
    expect(repo.catchesOfFish(fish.id), hasLength(before));
    expect(find.textContaining('uložený v telefóne'), findsOneWidget);
    expect(find.text('1 úlovok čaká na odoslanie.'), findsOneWidget);

    // Signál je späť: úlovok sa odošle s pôvodným časom.
    repo.simulateOffline = false;
    expect(await repo.syncPending(), 1);
    await tester.pumpAndSettle();
    expect(repo.pending, isEmpty);
    final sent = repo.catchesOfFish(fish.id);
    expect(sent, hasLength(before + 1));
    expect(sent.any((c) => c.caughtAt == when && c.weightKg == 12.5), isTrue);
    expect(find.textContaining('čaká na odoslanie'), findsNothing);
  });

  testWidgets('upozornenia: niekto chytil tvoju rybu', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    // Jozef pomenoval Matildu, Peter ju chytil.
    await repo.signIn(email: 'jozef@example.com', password: 'x');
    expect(repo.unreadNotifications, 1);
    await tester.pumpWidget(SupinaApp(repo: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Upozornenia').first);
    await tester.pumpAndSettle();
    expect(find.text('Peter chytil Matilda!'), findsOneWidget);
    expect(repo.unreadNotifications, 0);
    await tester.tap(find.text('Peter chytil Matilda!'));
    await tester.pumpAndSettle();
    expect(find.byType(CatchScreen), findsOneWidget);

    // Peter: lajk a komentár; zablokovaný rybár zmizne.
    await repo.signIn(email: 'peter@example.com', password: 'x');
    expect(
      repo.unreadNotifications,
      3,
    ); // Marek chytil Jazveca + lajk + komentár
    await repo.setBlocked('a3', true);
    expect(repo.unreadNotifications, 1);
    expect(repo.notifications.single.kind, NotificationKind.comment);
  });

  testWidgets('moja ryba sa vrátila: zdieľanie a prvé kroky', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    await tester.pumpWidget(SupinaApp(repo: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Upozornenia').first);
    await tester.pumpAndSettle();
    expect(find.text('Marek chytil Jazvec!'), findsOneWidget);
    expect(find.byTooltip('Zdieľať: Jazvec sa vrátila'), findsOneWidget);
    // Len pri „chytil tvoju rybu“, nie pri lajku či komentári.
    expect(find.byIcon(Icons.ios_share), findsOneWidget);

    // Nový rybár bez úlovkov vidí prvé kroky.
    await repo.signUp(email: 'novy@example.com', password: 'x', name: 'Nový');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(SupinaApp(repo: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sezóna'));
    await tester.pumpAndSettle();
    expect(find.text('Prvé kroky'), findsOneWidget);
    expect(find.text('Pridať prvý úlovok'), findsOneWidget);
  });

  testWidgets('veľké písmo (200 %): hlavné obrazovky bez pretečenia', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = MockRepository();
    await repo.signIn(email: 'peter@example.com', password: 'x');
    await tester.pumpWidget(SupinaApp(repo: repo));
    await tester.pumpAndSettle();
    for (final tab in ['Sezóna', 'Revíry', 'Profil', 'Úlovky']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
  });
}
