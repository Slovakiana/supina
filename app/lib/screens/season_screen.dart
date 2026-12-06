import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/stats.dart';
import '../share/export_csv.dart';
import '../share/share_card.dart';
import '../theme.dart';
import '../widgets/catch_tile.dart';
import '../widgets/pending.dart';
import '../widgets/ui.dart';
import 'add_catch_screen.dart';
import 'notifications_screen.dart';
import '../l10n.dart';

List<String> get _months => [
  tr('január'),
  tr('február'),
  tr('marec'),
  tr('apríl'),
  tr('máj'),
  tr('jún'), //
  tr('júl'),
  tr('august'),
  tr('september'),
  tr('október'),
  tr('november'),
  tr('december'),
];

String _kg(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

/// Moja sezóna: osobný prehľad rybára, užitočný aj bez ostatných.
class SeasonScreen extends StatefulWidget {
  const SeasonScreen({super.key});

  @override
  State<SeasonScreen> createState() => _SeasonScreenState();
}

class _SeasonScreenState extends State<SeasonScreen> {
  int _year = DateTime.now().year;

  void _addCatch() => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const AddCatchScreen()));

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final me = repo.currentAngler;
    if (me == null) return const SizedBox.shrink();
    final s = seasonStats(repo, me.id, _year);
    final years = {
      DateTime.now().year,
      for (final c in repo.catchesOfAngler(me.id)) c.caughtAt.year,
    }.toList()..sort((a, b) => b.compareTo(a));

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: repo.refresh,
        edgeOffset: 120,
        child: CustomScrollView(
          slivers: [
            SliverAppBar.large(
              title: Text(trf('Sezóna {0}', [_year])),
              actions: [
                if (years.length > 1)
                  PopupMenuButton<int>(
                    tooltip: tr('Iný rok'),
                    icon: const Icon(Icons.calendar_month),
                    onSelected: (y) => setState(() => _year = y),
                    itemBuilder: (_) => [
                      for (final y in years)
                        PopupMenuItem(value: y, child: Text('$y')),
                    ],
                  ),
                if (s.catches.isNotEmpty)
                  Builder(
                    builder: (ctx) => IconButton(
                      tooltip: tr('Zdieľať sezónu'),
                      icon: const Icon(Icons.ios_share),
                      onPressed: () => shareSeason(ctx, s),
                    ),
                  ),
                if (s.catches.isNotEmpty)
                  Builder(
                    builder: (ctx) => IconButton(
                      tooltip: tr('Export sumára (CSV)'),
                      icon: const Icon(Icons.table_view_outlined),
                      onPressed: () => shareSeasonCsv(ctx, _year),
                    ),
                  ),
                const NotificationBell(),
              ],
            ),
            const SliverToBoxAdapter(child: OfflineBanner()),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 112),
              sliver: SliverList.list(
                children: [
                  _Hero(stats: s, name: me.name),
                  const SizedBox(height: 12),
                  if (s.catches.isEmpty && repo.catchesOfAngler(me.id).isEmpty)
                    const FirstSteps()
                  else if (s.catches.isEmpty)
                    EmptyState(
                      icon: Icons.phishing,
                      title: tr('Sezóna sa ešte nezačala'),
                      message: tr(
                        'Pridaj prvý úlovok. Šupina k nemu zapíše počasie, '
                        'a ak rybu ešte nikto nechytil, pomenuješ ju ty.',
                      ),
                      action: FilledButton.icon(
                        onPressed: _addCatch,
                        icon: const Icon(Icons.add_a_photo),
                        label: Text(tr('Pridať úlovok')),
                      ),
                    )
                  else ...[
                    Row(
                      children: [
                        _Stat(
                          icon: Icons.set_meal,
                          value: '${s.catches.length}',
                          label: tr('úlovkov'),
                        ),
                        _Stat(
                          icon: Icons.fingerprint,
                          value: '${s.distinctFish}',
                          label: tr('rôznych rýb'),
                        ),
                        _Stat(
                          icon: Icons.edit,
                          value: '${s.namedFish}',
                          label: tr('pomenovaných'),
                          color: Brand.amber,
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        _Stat(
                          icon: Icons.replay,
                          value: '${s.recaptures}',
                          label: tr('znovu chytených'),
                        ),
                        _Stat(
                          icon: Icons.scale,
                          value: _kg(s.totalKg),
                          label: 'kg spolu',
                        ),
                        // Podiel pustených z úlovkov, kde to rybár zapísal
                        // („0 pustených“ by pôsobilo zle, keď to len chýba).
                        _Stat(
                          icon: Icons.waves,
                          value: switch (s.catches
                              .where((c) => c.extras.released != null)
                              .length) {
                            0 => '–',
                            final n => '${(100 * s.released / n).round()} %',
                          },
                          label: tr('pustených'),
                        ),
                      ],
                    ),
                    _Insights(stats: s),
                    SectionHeader(tr('Moje úlovky')),
                    for (final c in s.catches.take(10))
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: CatchTile(c: c),
                      ),
                  ],
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.group_add),
                      title: Text(tr('Pozvi parťáka')),
                      subtitle: Text(
                        tr(
                          'Šupina je lepšia, keď vidíš, kto ešte chytil tvoje ryby.',
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => shareInvite(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hlavná karta: osobný rekord a najbližší cieľ.
class _Hero extends StatelessWidget {
  const _Hero({required this.stats, required this.name});
  final SeasonStats stats;
  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pb = stats.personalBest;
    final best = stats.seasonBest;
    final toClub = stats.toNextClubKg;
    return Card(
      color: Brand.lake,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ahoj, $name',
              style: theme.textTheme.titleMedium?.copyWith(
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              best == null
                  ? tr('Tento rok zatiaľ bez úlovku')
                  : trf('Najväčšia ryba sezóny: {0} kg', [_kg(best.weightKg!)]),
              style: theme.textTheme.headlineSmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (pb != null) ...[
              const SizedBox(height: 4),
              Text(
                trf('Osobný rekord: {0} kg', [_kg(pb.weightKg!)]),
                style: const TextStyle(color: Colors.white70),
              ),
            ],
            if (stats.nextClub != null) ...[
              const SizedBox(height: 16),
              Text(
                toClub == null || pb == null
                    ? trf('Cieľ: klub {0} kg', [stats.nextClub])
                    : trf('Ešte {0} kg do klubu {1} kg', [
                        _kg(toClub),
                        stats.nextClub,
                      ]),
                style: const TextStyle(
                  color: Brand.amber,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: ((pb?.weightKg ?? 0) / stats.nextClub!).clamp(0, 1),
                  minHeight: 8,
                  color: Brand.amber,
                  backgroundColor: Colors.white24,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Čo funguje: nástraha, mesiac, počasie.
class _Insights extends StatelessWidget {
  const _Insights({required this.stats});
  final SeasonStats stats;

  @override
  Widget build(BuildContext context) {
    final w = stats.weather;
    final rows = <(IconData, String, String)>[
      if (stats.topBait case (final bait, final n))
        (Icons.set_meal_outlined, tr('Najlepšia nástraha'), '$bait ($n×)'),
      if (stats.bestMonth case (final m, final n))
        (Icons.event, tr('Najlepší mesiac'), '${_months[m - 1]} ($n×)'),
      if (w != null) ...[
        (
          Icons.speed,
          tr('Tlak pri úlovkoch'),
          '${w.avgPressure.round()} hPa'
              '${w.trend.isEmpty ? '' : ', najčastejšie ${w.trend}'}',
        ),
        (
          Icons.thermostat,
          tr('Priemerná teplota'),
          '${w.avgTemp.toStringAsFixed(0)} °C',
        ),
        (Icons.nightlight_round, tr('Mesiac'), w.moon),
      ],
    ];
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          tr(
            'Zapisuj nástrahu a nechaj appku zistiť počasie. Po pár úlovkoch '
            'tu uvidíš, kedy a na čo ti beru.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(tr('Kedy a na čo beru')),
        Card(
          child: Column(
            children: [
              for (final (icon, label, value) in rows)
                ListTile(
                  dense: true,
                  leading: Icon(icon),
                  title: Text(label),
                  trailing: Text(
                    value,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
        ),
        if (w != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              trf('Z {0} úlovkov s počasím.', [w.samples]),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.icon,
    required this.value,
    required this.label,
    this.color,
  });
  final IconData icon;
  final String value;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          child: Column(
            children: [
              Icon(icon, color: color ?? theme.colorScheme.primary),
              const SizedBox(height: 6),
              Text(
                value,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Prvé kroky nového rybára: revír, upozornenia, prvý úlovok.
class FirstSteps extends StatefulWidget {
  const FirstSteps({super.key});

  @override
  State<FirstSteps> createState() => _FirstStepsState();
}

class _FirstStepsState extends State<FirstSteps> {
  String? _waterId;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final theme = Theme.of(context);
    final water = _waterId == null ? null : repo.maybeWater(_waterId!);
    Widget step(
      int n,
      bool done,
      String title,
      String text, {
      Widget? trailing,
      VoidCallback? onTap,
    }) => ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: done
            ? Brand.amber
            : theme.colorScheme.surfaceContainerHighest,
        foregroundColor: done ? Colors.black : theme.colorScheme.onSurface,
        child: done ? const Icon(Icons.check, size: 20) : Text('$n'),
      ),
      title: Text(title),
      subtitle: Text(text),
      trailing: trailing,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(tr('Prvé kroky'), style: theme.textTheme.titleLarge),
            ),
            step(
              1,
              water != null,
              water?.name ?? tr('Kde rybáriš?'),
              water == null
                  ? tr('Vyber revír. Ryby sa porovnávajú v rámci revíru.')
                  : tr('Úlovky sa budú porovnávať s rybami odtiaľto.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final id = await showWaterPicker(context, selected: _waterId);
                if (id != null) setState(() => _waterId = id);
              },
            ),
            step(
              2,
              true,
              tr('Dozvieš sa, keď ju niekto chytí'),
              tr(
                'Keď niekto chytí rybu, ktorú si pomenoval, uvidíš to pod '
                'zvončekom hore. Nič netreba povoľovať.',
              ),
            ),
            step(
              3,
              false,
              tr('Pridaj prvý úlovok'),
              tr('Aj starší z galérie: dátum sa načíta z fotky.'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: FilledButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AddCatchScreen(initialWaterId: _waterId),
                  ),
                ),
                icon: const Icon(Icons.add_a_photo),
                label: Text(tr('Pridať prvý úlovok')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
