import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app_scope.dart';
import '../models.dart';
import '../screens/fish_screen.dart';

final dateFmt = DateFormat('d. M. yyyy', 'sk');

String measures(Catch c) => [
  if (c.weightKg != null) '${c.weightKg!.toStringAsFixed(1)} kg',
  if (c.lengthCm != null) '${c.lengthCm!.toStringAsFixed(0)} cm',
].join(' · ');

class CatchPhoto extends StatelessWidget {
  const CatchPhoto({super.key, required this.path, this.size = 56});
  final String? path;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = path;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox.square(
        dimension: size,
        child: p != null
            ? (p.startsWith('http')
                  ? Image.network(
                      p,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
                    )
                  : Image.file(File(p), fit: BoxFit.cover))
            : ColoredBox(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: const Icon(Icons.set_meal),
              ),
      ),
    );
  }
}

/// Riadok úlovku vo feede a v histórii ryby.
class CatchTile extends StatelessWidget {
  const CatchTile({super.key, required this.c, this.showFish = true});
  final Catch c;
  final bool showFish;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final fish = repo.fishById(c.fishId);
    final angler = repo.anglerById(c.anglerId);
    final water = repo.waterById(fish.waterId);
    return ListTile(
      leading: CatchPhoto(path: c.photoPath),
      title: Text(showFish ? '${fish.name} · ${fish.species}' : angler.name),
      subtitle: Text(
        [
          if (showFish) angler.name,
          water.name,
          dateFmt.format(c.caughtAt),
          measures(c),
        ].where((s) => s.isNotEmpty).join(' · '),
      ),
      onTap: showFish
          ? () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => FishScreen(fishId: fish.id),
              ),
            )
          : null,
    );
  }
}
