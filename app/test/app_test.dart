import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supina/data/mock_repository.dart';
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

    await tester.tap(find.textContaining('Matilda').first);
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
}
