import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/stats.dart';
import '../theme.dart';
import '../widgets/catch_tile.dart';
import '../widgets/ui.dart';
import '../widgets/weight_chart.dart';
import 'angler_screen.dart';
import 'art_screen.dart';
import 'catch_screen.dart';

/// Profil konkrétnej ryby: fotka v hlavičke, kto ju pomenoval, štatistiky,
/// galéria, graf váhy a história úlovkov.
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
        body: const Center(
          child: EmptyState(
            icon: Icons.set_meal,
            title: 'Táto ryba už v appke nie je',
          ),
        ),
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
    final scheme = theme.colorScheme;
    final cover = withPhoto.firstOrNull?.photoPath;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: cover == null ? null : 300,
            foregroundColor: cover == null ? null : Colors.white,
            iconTheme: cover == null
                ? null
                : const IconThemeData(
                    color: Colors.white,
                    shadows: [Shadow(blurRadius: 8)],
                  ),
            title: cover == null ? Text(fish.name) : null,
            flexibleSpace: cover == null
                ? null
                : FlexibleSpaceBar(
                    title: Text(
                      fish.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        shadows: [Shadow(blurRadius: 12)],
                      ),
                    ),
                    background: Stack(
                      fit: StackFit.expand,
                      children: [
                        photoImage(cover),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black26,
                                Colors.transparent,
                                Colors.black54,
                              ],
                              stops: [0, 0.4, 1],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${fish.species} · ${water.name}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AnglerScreen(anglerId: namedBy.id),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          AnglerAvatar(angler: namedBy, radius: 16),
                          const SizedBox(width: 8),
                          Text.rich(
                            TextSpan(
                              text: 'Pomenoval ',
                              children: [
                                TextSpan(
                                  text: namedBy.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _StatCard(
                        icon: Icons.repeat,
                        value: '${catches.length}×',
                        label: 'chytená',
                      ),
                      const SizedBox(width: 8),
                      _StatCard(
                        icon: Icons.groups_outlined,
                        value: '$anglers',
                        label: anglers == 1 ? 'rybár' : 'rybári',
                      ),
                      const SizedBox(width: 8),
                      _StatCard(
                        icon: Icons.emoji_events,
                        iconColor: Brand.amber,
                        value: record == null
                            ? '–'
                            : '${record.weightKg!.toStringAsFixed(1)} kg',
                        label: 'rekord',
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: catches.isEmpty
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ArtScreen(
                                catchId: (record ?? catches.first).id,
                              ),
                            ),
                          ),
                    icon: const Icon(Icons.palette_outlined),
                    label: const Text('Šupina Art – obraz na tričko'),
                  ),
                ],
              ),
            ),
          ),
          if (withPhoto.length > 1) ...[
            SliverToBoxAdapter(
              child: SectionHeader('Fotky (${withPhoto.length})'),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 120,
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
                    child: CatchPhoto(path: withPhoto[i].photoPath, size: 120),
                  ),
                ),
              ),
            ),
          ],
          if (weighed.length >= 2) ...[
            const SliverToBoxAdapter(child: SectionHeader('Váha v čase')),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
                    child: WeightChart(points: weighed),
                  ),
                ),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SectionHeader('História úlovkov')),
          SliverList.list(
            children: [
              for (final c in catches) CatchTile(c: c, showFish: false),
            ],
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.value,
    required this.label,
    this.iconColor,
  });
  final IconData icon;
  final String value;
  final String label;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          child: Column(
            children: [
              Icon(icon, color: iconColor ?? theme.colorScheme.primary),
              const SizedBox(height: 6),
              FittedBox(child: Text(value, style: theme.textTheme.titleLarge)),
              Text(label, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
