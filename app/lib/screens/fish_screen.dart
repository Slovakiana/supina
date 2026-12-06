import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/stats.dart';
import '../models.dart';
import '../share/share_card.dart';
import '../theme.dart';
import '../widgets/catch_tile.dart';
import '../widgets/ui.dart';
import '../widgets/weight_chart.dart';
import 'angler_screen.dart';
import 'art_screen.dart';
import 'catch_screen.dart';
import '../l10n.dart';

/// Premenovanie ryby (môže len ten, kto ju pomenoval).
Future<void> _rename(BuildContext context, Fish fish) async {
  final repo = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final ctrl = TextEditingController(text: fish.name);
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Premenovať rybu')),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        maxLength: 40,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: tr('Nové meno')),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(tr('Zrušiť')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          child: Text(tr('Uložiť')),
        ),
      ],
    ),
  );
  ctrl.dispose();
  if (name == null || name.isEmpty || name == fish.name) return;
  try {
    await repo.renameFish(fish.id, name);
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(trf('Nepodarilo sa: {0}', [e]))),
    );
  }
}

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
        body: Center(
          child: EmptyState(
            icon: Icons.set_meal,
            title: tr('Táto ryba už v appke nie je'),
          ),
        ),
      );
    }
    final water = repo.waterById(fish.waterId);
    final namedBy = repo.anglerById(fish.namedById);
    final catches = repo.catchesOfFish(fishId);
    final record = heaviest(catches, skip: repo.weightSuspect);
    final withPhoto = catches.where((c) => c.photoPath != null).toList();
    final measured =
        catches.where((c) => c.weightKg != null).length >= 2 ||
        catches.where((c) => c.lengthCm != null).length >= 2;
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
            actions: [
              Builder(
                builder: (ctx) => IconButton(
                  tooltip: tr('Pozvať parťáka'),
                  icon: const Icon(Icons.person_add_alt),
                  onPressed: () => shareInvite(ctx, fish: fish),
                ),
              ),
              if (repo.canRename(fish))
                IconButton(
                  tooltip: tr('Premenovať'),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _rename(context, fish),
                ),
            ],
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
                        photoImage(
                          cover,
                          semanticLabel: trf('Fotka ryby {0}', [fish.name]),
                          cacheWidth: thumbWidth(
                            context,
                            MediaQuery.sizeOf(context).width,
                          ),
                        ),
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
                    '${speciesLabel(fish.species)} · ${water.name}',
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
                              text: tr('Pomenoval '),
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
                        label: tr('chytená'),
                      ),
                      const SizedBox(width: 8),
                      _StatCard(
                        icon: Icons.groups_outlined,
                        value: '$anglers',
                        label: anglers == 1 ? tr('rybár') : tr('rybári'),
                      ),
                      const SizedBox(width: 8),
                      _StatCard(
                        icon: Icons.emoji_events,
                        iconColor: Brand.amber,
                        value: record == null
                            ? '–'
                            : '${dec(record.weightKg!, 1)} kg',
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
                    label: Text(tr('Šupina Art – obraz na tričko')),
                  ),
                ],
              ),
            ),
          ),
          if (withPhoto.length > 1) ...[
            SliverToBoxAdapter(
              child: SectionHeader(trf('Fotky ({0})', [withPhoto.length])),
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
          if (measured) ...[
            SliverToBoxAdapter(child: SectionHeader(tr('Ako rastie'))),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 12, 12, 4),
                    child: GrowthChart(catches: catches),
                  ),
                ),
              ),
            ),
          ],
          SliverToBoxAdapter(child: SectionHeader(tr('História úlovkov'))),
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
