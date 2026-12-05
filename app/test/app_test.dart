import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supina/data/mock_repository.dart';
import 'package:supina/data/stats.dart';
import 'package:supina/main.dart';
import 'package:supina/models.dart';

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
    expect(find.text('Najnovšie úlovky'), findsOneWidget);

    // Feed → detail úlovku → profil ryby.
    await tester.tap(find.textContaining('Matilda').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Matilda · Kapor lysec'));
    await tester.pumpAndSettle();
    expect(find.text('Pomenoval: Jozef'), findsOneWidget);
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
    expect(matches.map((m) => m.fish.id), contains(fish.id));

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
    // Petrov jediný úlovok Jazveca (c3): zmizne úlovok aj ryba.
    await repo.deleteCatch('c3');
    expect(repo.catchById('c3'), isNull);
    expect(repo.maybeFish('f2'), isNull);
  });

  test('štatistiky a rebríček', () async {
    final repo = MockRepository();
    final s = anglerStats(repo, 'a2');
    expect(s.catches, 2);
    expect(s.distinctFish, 2);
    expect(s.namedFish, 1);
    expect(s.record!.weightKg, 15.8);

    final board = waterLeaderboard(repo, 'w1');
    expect(board.totalCatches, 3);
    expect(board.heaviest.first.weightKg, 15.8); // Matildin rekord
    expect(board.heaviest, hasLength(2)); // každá ryba raz
    expect(board.topAnglers.first.angler.name, 'Peter');
    expect(board.mostCaught.single.fish.name, 'Matilda');
  });

  testWidgets('detail úlovku: lajk a komentár', (tester) async {
    final repo = MockRepository();
    await repo.signIn(email: 'marek@example.com', password: 'x');
    await tester.pumpWidget(SupinaApp(repo: repo));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Zelený blesk').first);
    await tester.pumpAndSettle();
    expect(find.text('Zatiaľ bez komentárov. Napíš prvý!'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Krásny amur');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.text('Krásny amur'), findsOneWidget);
    // Vlastný úlovok sa dá zmazať.
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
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
    expect(find.text('Matilda · 15.8 kg'), findsOneWidget);

    await tester.tap(find.text('Peter').first);
    await tester.pumpAndSettle();
    expect(find.text('Osobný rekord: 15.8 kg'), findsOneWidget);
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

    await open(find.textContaining('Matilda').first); // detail úlovku
    await open(find.textContaining('Matilda · Kapor lysec')); // ryba + graf
    expect(find.text('Váha v čase'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await open(find.text('Profil'));
    await open(find.byIcon(Icons.edit)); // úprava profilu
    expect(find.text('Upraviť profil'), findsOneWidget);
    await open(find.text('Zrušiť'));
    await open(find.text('Úlovky'));
    await open(find.text('Úlovok')); // nový úlovok
    expect(find.text('Rozpoznať rybu'), findsOneWidget);
  });
}
