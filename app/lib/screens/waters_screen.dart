import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../models.dart';
import '../data/stats.dart';
import '../widgets/catch_tile.dart';
import 'angler_screen.dart';
import 'catch_screen.dart';
import 'fish_screen.dart';

class WatersScreen extends StatelessWidget {
  const WatersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final waters = repo.waters;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Revíry'),
        actions: [
          IconButton(
            tooltip: 'Pridať revír',
            icon: const Icon(Icons.add_location_alt),
            onPressed: () => showAddWaterDialog(context),
          ),
        ],
      ),
      body: ListView(
        children: [
          if (waters.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Text(
                    'Zatiaľ tu nie je žiadny revír.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => showAddWaterDialog(context),
                    icon: const Icon(Icons.add_location_alt),
                    label: const Text('Pridať revír'),
                  ),
                ],
              ),
            ),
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

/// Revír: zoznam známych rýb a rebríčky.
class WaterScreen extends StatelessWidget {
  const WaterScreen({super.key, required this.waterId});
  final String waterId;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final water = repo.waterById(waterId);
    final fish = repo.fishInWater(waterId);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(water.name),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.set_meal), text: 'Ryby'),
              Tab(icon: Icon(Icons.emoji_events), text: 'Rebríček'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            fish.isEmpty
                ? const Center(
                    child: Text('V tomto revíri zatiaľ nikto nič nechytil.'),
                  )
                : ListView(
                    children: [
                      for (final f in fish)
                        Builder(
                          builder: (context) {
                            final catches = repo.catchesOfFish(f.id);
                            final withPhoto = catches.where(
                              (c) => c.photoPath != null,
                            );
                            final record = heaviest(catches);
                            return ListTile(
                              leading: CatchPhoto(
                                path: withPhoto.isEmpty
                                    ? null
                                    : withPhoto.first.photoPath,
                                size: 48,
                              ),
                              title: Text(f.name),
                              subtitle: Text(
                                [
                                  f.species,
                                  'chytená ${catches.length}×',
                                  if (record != null)
                                    '${record.weightKg!.toStringAsFixed(1)} kg',
                                ].join(' · '),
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
            _Leaderboard(waterId: waterId),
          ],
        ),
      ),
    );
  }
}

class _Leaderboard extends StatelessWidget {
  const _Leaderboard({required this.waterId});
  final String waterId;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final board = waterLeaderboard(repo, waterId);
    final theme = Theme.of(context);
    if (board.totalCatches == 0) {
      return const Center(child: Text('Rebríček sa naplní prvými úlovkami.'));
    }
    Widget heading(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(t, style: theme.textTheme.titleMedium),
    );
    Widget rank(int i) => CircleAvatar(
      radius: 14,
      backgroundColor: switch (i) {
        0 => Colors.amber,
        1 => Colors.grey.shade400,
        2 => Colors.brown.shade300,
        _ => theme.colorScheme.surfaceContainerHighest,
      },
      child: Text('${i + 1}', style: const TextStyle(fontSize: 13)),
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (board.heaviest.isNotEmpty) ...[
          heading('Najťažšie ryby'),
          for (final (i, c) in board.heaviest.indexed)
            ListTile(
              leading: rank(i),
              title: Text(
                '${repo.fishById(c.fishId).name} · '
                '${c.weightKg!.toStringAsFixed(1)} kg',
              ),
              subtitle: Text(
                '${repo.anglerById(c.anglerId).name} · '
                '${dateFmt.format(c.caughtAt)}',
              ),
              trailing: CatchPhoto(path: c.photoPath, size: 44),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CatchScreen(catchId: c.id),
                ),
              ),
            ),
        ],
        heading('Najaktívnejší rybári'),
        for (final (i, a) in board.topAnglers.indexed)
          ListTile(
            leading: rank(i),
            title: Text(a.angler.name),
            trailing: Text(
              '${a.count} ${a.count == 1
                  ? 'úlovok'
                  : a.count < 5
                  ? 'úlovky'
                  : 'úlovkov'}',
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AnglerScreen(anglerId: a.angler.id),
              ),
            ),
          ),
        if (board.mostCaught.isNotEmpty) ...[
          heading('Najčastejšie chytené ryby'),
          for (final (i, f) in board.mostCaught.indexed)
            ListTile(
              leading: rank(i),
              title: Text(f.fish.name),
              subtitle: Text(f.fish.species),
              trailing: Text('${f.count}×'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => FishScreen(fishId: f.fish.id),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// Dialóg na pridanie revíru. Vráti nový revír alebo `null`.
Future<Water?> showAddWaterDialog(BuildContext context) => showDialog<Water>(
  context: context,
  builder: (_) => const _AddWaterDialog(),
);

class _AddWaterDialog extends StatefulWidget {
  const _AddWaterDialog();

  @override
  State<_AddWaterDialog> createState() => _AddWaterDialogState();
}

class _AddWaterDialogState extends State<_AddWaterDialog> {
  final _name = TextEditingController();
  final _location = TextEditingController();
  WaterType _type = WaterType.private;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Zadaj názov revíru');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final w = await AppScope.of(context)
          .addWater(name: name, type: _type, location: _location.text.trim());
      if (mounted) Navigator.pop(context, w);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Nepodarilo sa uložiť: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nový revír'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Názov'),
            ),
            TextField(
              controller: _location,
              decoration: const InputDecoration(labelText: 'Obec / lokalita'),
            ),
            const SizedBox(height: 16),
            SegmentedButton<WaterType>(
              segments: const [
                ButtonSegment(
                  value: WaterType.private,
                  label: Text('Súkromný'),
                ),
                ButtonSegment(value: WaterType.union, label: Text('Zväzový')),
              ],
              selected: {_type},
              onSelectionChanged: (v) => setState(() => _type = v.first),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Zrušiť'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Uložiť'),
        ),
      ],
    );
  }
}
