import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../widgets/catch_tile.dart';

/// Profil konkrétnej ryby: meno, kto ju pomenoval a história úlovkov.
class FishScreen extends StatelessWidget {
  const FishScreen({super.key, required this.fishId});
  final String fishId;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final fish = repo.fishById(fishId);
    final water = repo.waterById(fish.waterId);
    final namedBy = repo.anglerById(fish.namedById);
    final catches = repo.catchesOfFish(fishId);
    final weights = catches.map((c) => c.weightKg).whereType<double>();
    final maxWeight = weights.isEmpty
        ? null
        : weights.reduce((a, b) => a > b ? a : b);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(fish.name)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CatchPhoto(
                  path: catches.isEmpty ? null : catches.first.photoPath,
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
                      Text('Pomenoval: ${namedBy.name}'),
                      Text(
                        'Chytená ${catches.length}×'
                        '${maxWeight != null ? ' · rekord ${maxWeight.toStringAsFixed(1)} kg' : ''}',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('História úlovkov', style: theme.textTheme.titleMedium),
          ),
          for (final c in catches) CatchTile(c: c, showFish: false),
        ],
      ),
    );
  }
}
