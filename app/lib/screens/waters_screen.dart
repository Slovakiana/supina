import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../models.dart';
import 'fish_screen.dart';

class WatersScreen extends StatelessWidget {
  const WatersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final waters = AppScope.of(context).waters;
    return Scaffold(
      appBar: AppBar(title: const Text('Revíry')),
      body: ListView(
        children: [
          for (final w in waters)
            ListTile(
              leading: Icon(
                w.type == WaterType.private ? Icons.lock : Icons.groups,
              ),
              title: Text(w.name),
              subtitle: Text('${w.type.label} · ${w.location}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => WaterScreen(waterId: w.id),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Zoznam známych rýb v revíri.
class WaterScreen extends StatelessWidget {
  const WaterScreen({super.key, required this.waterId});
  final String waterId;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final water = repo.waterById(waterId);
    final fish = repo.fishInWater(waterId);
    return Scaffold(
      appBar: AppBar(title: Text(water.name)),
      body: fish.isEmpty
          ? const Center(
              child: Text('V tomto revíri zatiaľ nikto nič nechytil.'),
            )
          : ListView(
              children: [
                for (final f in fish)
                  Builder(
                    builder: (context) {
                      final catches = repo.catchesOfFish(f.id);
                      return ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.set_meal),
                        ),
                        title: Text(f.name),
                        subtitle: Text(
                          '${f.species} · chytená ${catches.length}×',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FishScreen(fishId: f.id),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
    );
  }
}
