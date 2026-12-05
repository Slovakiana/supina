import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/stats.dart';
import '../widgets/catch_tile.dart';
import '../widgets/weight_chart.dart';
import 'angler_screen.dart';
import 'catch_screen.dart';

/// Profil konkrétnej ryby: meno, kto ju pomenoval, galéria, graf váhy
/// a história úlovkov.
class FishScreen extends StatelessWidget {
  const FishScreen({super.key, required this.fishId});
  final String fishId;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final fish = repo.maybeFish(fishId);
    if (fish == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Táto ryba už v appke nie je.')),
      );
    }
    final water = repo.waterById(fish.waterId);
    final namedBy = repo.anglerById(fish.namedById);
    final catches = repo.catchesOfFish(fishId);
    final record = heaviest(catches);
    final withPhoto = catches.where((c) => c.photoPath != null).toList();
    final weighed = [
      for (final c in catches)
        if (c.weightKg != null) (c.caughtAt, c.weightKg!),
    ];
    final anglers = catches.map((c) => c.anglerId).toSet().length;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(fish.name)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CatchPhoto(
                  path: withPhoto.isEmpty ? null : withPhoto.first.photoPath,
                  size: 96,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(fish.name, style: theme.textTheme.headlineSmall),
                      Text('${fish.species} · ${water.name}'),
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => AnglerScreen(anglerId: namedBy.id),
                          ),
                        ),
                        child: Text(
                          'Pomenoval: ${namedBy.name}',
                          style: TextStyle(color: theme.colorScheme.primary),
                        ),
                      ),
                      Text(
                        'Chytená ${catches.length}× · $anglers '
                        '${anglers == 1 ? 'rybárom' : 'rybármi'}',
                      ),
                      if (record != null)
                        Text(
                          'Rekord ${record.weightKg!.toStringAsFixed(1)} kg '
                          '(${dateFmt.format(record.caughtAt)})',
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (withPhoto.length > 1) ...[
            _Heading('Fotky (${withPhoto.length})'),
            SizedBox(
              height: 110,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: withPhoto.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CatchScreen(catchId: withPhoto[i].id),
                    ),
                  ),
                  child: CatchPhoto(path: withPhoto[i].photoPath, size: 110),
                ),
              ),
            ),
          ],
          if (weighed.length >= 2) ...[
            const _Heading('Váha v čase'),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 16, 0),
              child: WeightChart(points: weighed),
            ),
          ],
          const Divider(height: 32),
          const _Heading('História úlovkov'),
          for (final c in catches) CatchTile(c: c, showFish: false),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}
