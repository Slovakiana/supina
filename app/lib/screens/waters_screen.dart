import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../models.dart';
import '../data/stats.dart';
import '../widgets/catch_tile.dart';
import '../theme.dart';
import '../widgets/ui.dart';
import 'angler_screen.dart';
import 'catch_screen.dart';
import 'fish_screen.dart';
import '../l10n.dart';

class WatersScreen extends StatelessWidget {
  const WatersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final waters = repo.waters;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            title: Text(tr('Revíry')),
            actions: [
              IconButton(
                tooltip: tr('Pridať revír'),
                icon: const Icon(Icons.add_location_alt_outlined),
                onPressed: () => showAddWaterDialog(context),
              ),
            ],
          ),
          if (waters.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: EmptyState(
                  icon: Icons.water,
                  title: tr('Zatiaľ žiadny revír'),
                  message: tr(
                    'Pridaj jazero, štrkovisko alebo rieku, '
                    'kde chytáš.',
                  ),
                  action: FilledButton.icon(
                    onPressed: () => showAddWaterDialog(context),
                    icon: const Icon(Icons.add_location_alt),
                    label: Text(tr('Pridať revír')),
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 112),
              sliver: SliverList.separated(
                itemCount: waters.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final w = waters[i];
                  final fishCount = repo.fishInWater(w.id).length;
                  final private = w.type == WaterType.private;
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => WaterScreen(waterId: w.id),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: private
                                    ? scheme.tertiaryContainer
                                    : scheme.primaryContainer,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Icon(
                                private ? Icons.lock_outline : Icons.groups,
                                color: private
                                    ? scheme.onTertiaryContainer
                                    : scheme.onPrimaryContainer,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    w.name,
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      w.type.label,
                                      if (w.location.isNotEmpty) w.location,
                                      plural(
                                        fishCount,
                                        'ryba',
                                        'ryby',
                                        tr('rýb'),
                                      ),
                                    ].join(' · '),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right,
                              color: scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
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
    final catches = fish.fold<int>(
      0,
      (n, f) => n + repo.catchesOfFish(f.id).length,
    );
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(water.name),
          actions: [
            if (repo.canEditWater(water))
              IconButton(
                tooltip: tr('Pravidlá revíru'),
                icon: const Icon(Icons.gavel),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => _RulesDialog(water: water),
                ),
              ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(104),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Row(
                    children: [
                      InfoPill(
                        label: water.type.label,
                        icon: water.type == WaterType.private
                            ? Icons.lock_outline
                            : Icons.groups,
                      ),
                      const SizedBox(width: 6),
                      InfoPill(
                        label: plural(fish.length, 'ryba', 'ryby', tr('rýb')),
                        icon: Icons.set_meal,
                      ),
                      const SizedBox(width: 6),
                      InfoPill(
                        label: plural(
                          catches,
                          tr('úlovok'),
                          tr('úlovky'),
                          tr('úlovkov'),
                        ),
                        icon: Icons.photo_camera_outlined,
                      ),
                    ],
                  ),
                ),
                TabBar(
                  tabs: [
                    Tab(text: tr('Ryby')),
                    Tab(text: tr('Rebríček')),
                  ],
                ),
              ],
            ),
          ),
        ),
        body: TabBarView(
          children: [
            fish.isEmpty && !water.hasRules
                ? Center(
                    child: EmptyState(
                      icon: Icons.set_meal,
                      title: tr('Zatiaľ tu nikto nič nechytil'),
                      message: tr(
                        'Prvý úlovok z tohto revíru si môžeš '
                        'pomenovať ty.',
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.only(top: 8, bottom: 32),
                    children: [
                      if (water.hasRules) _RulesCard(water: water),
                      for (final f in fish)
                        Builder(
                          builder: (context) {
                            final catches = repo.catchesOfFish(f.id);
                            final withPhoto = catches.where(
                              (c) => c.photoPath != null,
                            );
                            final record = heaviest(
                              catches,
                              skip: repo.weightSuspect,
                            );
                            final last = catches.isEmpty
                                ? null
                                : catches
                                      .map((c) => c.caughtAt)
                                      .reduce((a, b) => a.isAfter(b) ? a : b);
                            final unseen = unseenSeasons(last, DateTime.now());
                            return ListTile(
                              leading: CatchPhoto(
                                path: withPhoto.isEmpty
                                    ? null
                                    : withPhoto.first.photoPath,
                                size: 56,
                              ),
                              title: Text(f.name),
                              subtitle: Text(
                                [
                                      speciesLabel(f.species),
                                      trf('chytená {0}×', [catches.length]),
                                      if (record != null)
                                        '${dec(record.weightKg!, 1)} kg',
                                      if (last != null)
                                        trf('naposledy {0}', [
                                          DateFormat(
                                            'M/yyyy',
                                            dateLocale,
                                          ).format(last),
                                        ]),
                                    ].join(' · ') +
                                    (unseen > 0
                                        ? '\n${plural(unseen, tr('sezónu nevidená'), tr('sezóny nevidená'), tr('sezón nevidená'))}'
                                        : ''),
                              ),
                              isThreeLine: unseen > 0,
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
      return Center(
        child: EmptyState(
          icon: Icons.emoji_events_outlined,
          title: tr('Rebríček je zatiaľ prázdny'),
          message: tr('Naplní sa prvými úlovkami.'),
        ),
      );
    }
    Widget heading(String t) => SectionHeader(t);
    Widget rank(int i) => CircleAvatar(
      radius: 14,
      backgroundColor: switch (i) {
        0 => Brand.amber,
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
          heading(tr('Najťažšie ryby')),
          for (final (i, c) in board.heaviest.indexed)
            ListTile(
              leading: rank(i),
              title: Text('${repo.fishById(c.fishId).name} · ${c.weightLabel}'),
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
        heading(tr('Najaktívnejší rybári')),
        for (final (i, a) in board.topAnglers.indexed)
          ListTile(
            leading: rank(i),
            title: Text(a.angler.name),
            trailing: Text(
              '${a.count} ${a.count == 1
                  ? tr('úlovok')
                  : a.count < 5
                  ? tr('úlovky')
                  : tr('úlovkov')}',
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AnglerScreen(anglerId: a.angler.id),
              ),
            ),
          ),
        if (board.mostCaught.isNotEmpty) ...[
          heading(tr('Najčastejšie chytené ryby')),
          for (final (i, f) in board.mostCaught.indexed)
            ListTile(
              leading: rank(i),
              title: Text(f.fish.name),
              subtitle: Text(speciesLabel(f.fish.species)),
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
      setState(() => _error = tr('Zadaj názov revíru'));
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
          _error = trf('Nepodarilo sa uložiť: {0}', [e]);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Nový revír')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(labelText: tr('Názov')),
            ),
            TextField(
              controller: _location,
              decoration: InputDecoration(labelText: tr('Obec / lokalita')),
            ),
            const SizedBox(height: 16),
            SegmentedButton<WaterType>(
              segments: [
                ButtonSegment(
                  value: WaterType.private,
                  label: Text(tr('Súkromný')),
                ),
                ButtonSegment(
                  value: WaterType.union,
                  label: Text(tr('Zväzový')),
                ),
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
          child: Text(tr('Zrušiť')),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(tr('Uložiť')),
        ),
      ],
    );
  }
}

/// Pravidlá revíru: číslo, horná lovná miera kapra, poznámka.
class _RulesCard extends StatelessWidget {
  const _RulesCard({required this.water});
  final Water water;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.gavel, size: 20),
                const SizedBox(width: 8),
                Text(tr('Pravidlá revíru'), style: theme.textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 8),
            if (water.code case final code?)
              Text(trf('Číslo revíru: {0}', [code])),
            if (water.carpMaxCm case final max?)
              Text(trf('Horná lovná miera kapra: {0} cm', [max])),
            if (water.rulesNote case final note? when note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(note),
              ),
          ],
        ),
      ),
    );
  }
}

/// Úprava pravidiel revíru (len zakladateľ revíru).
class _RulesDialog extends StatefulWidget {
  const _RulesDialog({required this.water});
  final Water water;

  @override
  State<_RulesDialog> createState() => _RulesDialogState();
}

class _RulesDialogState extends State<_RulesDialog> {
  late final _code = TextEditingController(text: widget.water.code ?? '');
  late final _max = TextEditingController(
    text: widget.water.carpMaxCm?.toString() ?? '',
  );
  late final _note = TextEditingController(text: widget.water.rulesNote ?? '');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _max.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final maxText = _max.text.trim();
    final max = maxText.isEmpty ? null : int.tryParse(maxText);
    if (maxText.isNotEmpty && (max == null || max < 30 || max > 150)) {
      setState(() => _error = tr('Lovná miera musí byť 30 až 150 cm.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final w = widget.water;
    try {
      await AppScope.of(context).updateWaterRules(
        Water(
          id: w.id,
          name: w.name,
          type: w.type,
          location: w.location,
          code: _code.text.trim().isEmpty ? null : _code.text.trim(),
          carpMaxCm: max,
          rulesNote: _note.text.trim().isEmpty ? null : _note.text.trim(),
          createdById: w.createdById,
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = trf('Nepodarilo sa uložiť: {0}', [e]);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Pravidlá revíru')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _code,
            maxLength: 20,
            decoration: InputDecoration(
              labelText: tr('Číslo revíru'),
              helperText: tr('Pre sumár úlovkov'),
            ),
          ),
          TextField(
            controller: _max,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: tr('Horná lovná miera kapra'),
              suffixText: 'cm',
            ),
          ),
          TextField(
            controller: _note,
            maxLength: 500,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(
              labelText: tr('Ďalšie pravidlá'),
              hintText: tr('Napr. len chyť a pusť, podložka povinná'),
            ),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: Text(tr('Zrušiť')),
      ),
      FilledButton(onPressed: _busy ? null : _save, child: Text(tr('Uložiť'))),
    ],
  );
}
