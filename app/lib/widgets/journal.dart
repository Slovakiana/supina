import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../l10n.dart';

/// Polia rybárskeho denníka (nástraha, montáž, miesto, starostlivosť…).
class JournalController {
  JournalController([CatchExtras e = const CatchExtras()])
    : bait = TextEditingController(text: e.bait ?? ''),
      rig = TextEditingController(text: e.rig ?? ''),
      depth = TextEditingController(text: _fmt(e.depthM)),
      spot = TextEditingController(text: e.spot ?? ''),
      distance = TextEditingController(text: _fmt(e.distanceM)),
      baiting = TextEditingController(text: e.baiting ?? ''),
      flavor = TextEditingController(text: e.flavor ?? ''),
      size = TextEditingController(text: e.sizeMm?.toString() ?? ''),
      sling = TextEditingController(text: _fmt(e.slingKg)),
      injury = TextEditingController(text: e.injury ?? ''),
      bottom = e.bottom,
      shared = e.journalShared,
      estimated = e.weightEstimated,
      released = e.released,
      treated = e.treated,
      outOfWaterS = e.outOfWaterS,
      _details = e.details,
      _journal = e.journal,
      weather = e.weather;

  final TextEditingController bait;
  final TextEditingController rig;
  final TextEditingController depth;

  /// Prút alebo miesto.
  final TextEditingController spot;

  /// Vzdialenosť od brehu (m).
  final TextEditingController distance;

  /// Krmenie.
  final TextEditingController baiting;

  /// Príchuť a priemer boilies.
  final TextEditingController flavor;
  final TextEditingController size;

  /// Hmotnosť vážiaceho vaku (odpočíta sa od váhy).
  final TextEditingController sling;
  final TextEditingController injury;
  String? bottom;

  /// Nástrahu a miesto vidia aj ostatní.
  bool shared;

  /// Váha je len odhad.
  bool estimated;
  bool? released;
  bool? treated;
  int? outOfWaterS;
  Weather? weather;

  /// Pôvodné ďalšie údaje (aby sa neznáme kľúče pri úprave nestratili).
  final Map<String, dynamic> _details;
  final Map<String, dynamic> _journal;

  static String _fmt(double? v) => v == null
      ? ''
      : v.toStringAsFixed(v % 1 == 0 ? 0 : 1).replaceAll('.', ',');

  static String? _text(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  static double? _num(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  /// Váha ryby bez vaku: z údaja na váhe odpočíta vak.
  double? netWeight(double? scale) {
    final tare = _num(sling);
    if (scale == null || tare == null || tare <= 0) return scale;
    final net = scale - tare;
    return net > 0 ? double.parse(net.toStringAsFixed(2)) : null;
  }

  CatchExtras get value => CatchExtras(
    bait: _text(bait),
    rig: _text(rig),
    depthM: _num(depth),
    released: released,
    weather: weather,
    details: {
      ..._details,
      'out_of_water_s': outOfWaterS,
      'treated': treated,
      'injury': _text(injury),
      'sling_kg': switch (_num(sling)) {
        final v? when v > 0 => v,
        _ => null,
      },
      'weight_estimated': estimated ? true : null,
    }..removeWhere((_, v) => v == null),
    journal: {
      ..._journal,
      'spot': _text(spot),
      'distance_m': _num(distance),
      'baiting': _text(baiting),
      'bottom': bottom,
      'flavor': _text(flavor),
      'size_mm': int.tryParse(size.text.trim()),
    }..removeWhere((_, v) => v == null),
    journalShared: shared,
  );

  void dispose() {
    for (final c in [
      bait,
      rig,
      depth,
      spot,
      distance,
      baiting,
      flavor,
      size,
      sling,
      injury,
    ]) {
      c.dispose();
    }
  }
}

/// Časté nástrahy a montáže kaprárov (návrhy pri písaní).
List<String> get baitSuggestions => [
  tr('Boilie'),
  tr('Pop-up'),
  tr('Wafter'),
  tr('Kukurica'),
  tr('Tigrí orech'),
  tr('Pelety'),
  tr('Partikel'),
];
List<String> get rigSuggestions => [
  tr('Method feeder'),
  tr('Chod'),
  tr('Ronnie rig'),
  tr('Hair rig'),
  tr('Zig rig'),
  tr('Chod rig'),
  tr('Helikoptéra'),
  tr('Inline olovo'),
  tr('Spinner rig'),
  tr('Multi rig'),
  tr('D-rig'),
  tr('PVA vrecko'),
];
List<String> get bottomOptions => [
  tr('Bahno'),
  tr('Štrk'),
  tr('Piesok'),
  tr('Tráva'),
  tr('Kamene'),
  tr('Íl'),
];

/// Návrhy: najprv to, čo rybár sám používa najčastejšie, potom bežné.
List<String> learnedSuggestions(
  Iterable<String?> mine,
  List<String> common, {
  int max = 8,
}) {
  final counts = <String, int>{};
  for (final m in mine) {
    final t = m?.trim();
    if (t == null || t.isEmpty) continue;
    counts[t] = (counts[t] ?? 0) + 1;
  }
  final own = counts.keys.toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  final lower = {for (final o in own) o.toLowerCase()};
  return [
    ...own.take(max),
    for (final c in common)
      if (!lower.contains(c.toLowerCase())) c,
  ].take(max).toList();
}

class JournalFields extends StatefulWidget {
  const JournalFields({
    super.key,
    required this.controller,
    this.history = const [],
  });
  final JournalController controller;

  /// Predchádzajúce zápisy rybára (na návrhy).
  final List<CatchExtras> history;

  @override
  State<JournalFields> createState() => _JournalFieldsState();
}

class _JournalFieldsState extends State<JournalFields> {
  Widget _suggest(TextEditingController c, List<String> items) => Wrap(
    spacing: 6,
    children: [
      for (final s in items)
        ActionChip(
          label: Text(s),
          visualDensity: VisualDensity.compact,
          onPressed: () => setState(() => c.text = s),
        ),
    ],
  );

  Widget _field(
    TextEditingController c,
    String label,
    IconData icon, {
    String? suffix,
    String? hint,
    bool number = false,
  }) => TextField(
    controller: c,
    maxLength: number ? null : 80,
    keyboardType: number
        ? const TextInputType.numberWithOptions(decimal: true)
        : null,
    textCapitalization: TextCapitalization.sentences,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
      prefixIcon: Icon(icon),
      counterText: '',
    ),
  );

  @override
  Widget build(BuildContext context) {
    final j = widget.controller;
    final h = widget.history;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _field(j.bait, tr('Nástraha'), Icons.set_meal_outlined),
        _suggest(
          j.bait,
          learnedSuggestions(h.map((e) => e.bait), baitSuggestions),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: _field(
                j.flavor,
                tr('Príchuť'),
                Icons.local_florist_outlined,
                hint: tr('Scopex, ananás…'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: _field(
                j.size,
                tr('Priemer'),
                Icons.circle_outlined,
                suffix: 'mm',
                number: true,
              ),
            ),
          ],
        ),
        _suggest(
          j.flavor,
          learnedSuggestions(h.map((e) => e.flavor), const [], max: 5),
        ),
        const SizedBox(height: 12),
        _field(j.rig, tr('Montáž'), Icons.phishing),
        _suggest(
          j.rig,
          learnedSuggestions(h.map((e) => e.rig), rigSuggestions),
        ),
        const SizedBox(height: 12),
        _field(
          j.spot,
          tr('Prút / miesto'),
          Icons.place_outlined,
          hint: tr('Napr. prút 2, pri ostrovčeku'),
        ),
        _suggest(
          j.spot,
          learnedSuggestions(h.map((e) => e.spot), const [], max: 4),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _field(
                j.distance,
                tr('Vzdialenosť'),
                Icons.straighten,
                suffix: 'm',
                number: true,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _field(
                j.depth,
                tr('Hĺbka'),
                Icons.water,
                suffix: 'm',
                number: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(tr('Dno'), style: theme.textTheme.labelLarge),
        Wrap(
          spacing: 6,
          children: [
            for (final b in bottomOptions)
              ChoiceChip(
                label: Text(b),
                visualDensity: VisualDensity.compact,
                selected: j.bottom == b,
                onSelected: (on) => setState(() => j.bottom = on ? b : null),
              ),
          ],
        ),
        const SizedBox(height: 12),
        _field(
          j.baiting,
          tr('Krmenie'),
          Icons.grain,
          hint: tr('Napr. 2 kg boilies + partikel, spomb'),
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: Icon(j.shared ? Icons.visibility : Icons.visibility_off),
          title: Text(tr('Ukázať nástrahu a miesto ostatným')),
          subtitle: Text(
            j.shared
                ? tr('Ostatní uvidia nástrahu, montáž aj miesto.')
                : tr('Nástrahu, montáž a miesto vidíš len ty.'),
          ),
          value: j.shared,
          onChanged: (v) => setState(() => j.shared = v),
        ),
      ],
    );
  }
}

/// Váženie: vážiaci vak (odpočíta sa) a odhad bez váhy.
class WeighingFields extends StatefulWidget {
  const WeighingFields({
    super.key,
    required this.controller,
    required this.weight,
  });
  final JournalController controller;

  /// Pole s údajom z váhy (s vakom).
  final TextEditingController weight;

  @override
  State<WeighingFields> createState() => _WeighingFieldsState();
}

class _WeighingFieldsState extends State<WeighingFields> {
  void _changed() => setState(() {});

  @override
  void initState() {
    super.initState();
    widget.weight.addListener(_changed);
    widget.controller.sling.addListener(_changed);
  }

  @override
  void dispose() {
    widget.weight.removeListener(_changed);
    widget.controller.sling.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final j = widget.controller;
    final scale = double.tryParse(
      widget.weight.text.trim().replaceAll(',', '.'),
    );
    final net = j.netWeight(scale);
    final tare = JournalController._num(j.sling);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: j.sling,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: tr('Vážiaci vak (tara)'),
                  suffixText: 'kg',
                  prefixIcon: const Icon(Icons.shopping_bag_outlined),
                  helperText: tare != null && tare > 0 && net != null
                      ? trf('Čistá váha ryby: {0} kg', [dec(net, 2)])
                      : tr('Odpočíta sa od váhy'),
                ),
              ),
            ),
          ],
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(tr('Váha je len odhad')),
          subtitle: Text(tr('Nepočíta sa do rekordov a rebríčkov.')),
          value: j.estimated,
          onChanged: (v) => setState(() => j.estimated = v ?? false),
        ),
      ],
    );
  }
}

/// Starostlivosť o rybu: pustená, ošetrená, zranenie.
class FishCareFields extends StatefulWidget {
  const FishCareFields({super.key, required this.controller});
  final JournalController controller;

  @override
  State<FishCareFields> createState() => _FishCareFieldsState();
}

class _FishCareFieldsState extends State<FishCareFields> {
  @override
  Widget build(BuildContext context) {
    final j = widget.controller;
    return Column(
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.waves),
          title: Text(tr('Pustená späť')),
          value: j.released ?? false,
          onChanged: (v) => setState(() => j.released = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.healing),
          title: Text(tr('Ošetrená')),
          subtitle: Text(tr('Rany po háčiku vydezinfikované')),
          value: j.treated ?? false,
          onChanged: (v) => setState(() => j.treated = v),
        ),
        TextField(
          controller: j.injury,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: tr('Zranenie (ak má)'),
            hintText: tr('Napr. natrhnutá pera, chýba šupina pri chvoste'),
            prefixIcon: Icon(Icons.medical_information_outlined),
            counterText: '',
          ),
        ),
      ],
    );
  }
}

/// Stopky: ako dlho je ryba mimo vody. Po minúte žltá, po dvoch červená.
class OutOfWaterTimer extends StatefulWidget {
  const OutOfWaterTimer({super.key, required this.controller});
  final JournalController controller;

  @override
  State<OutOfWaterTimer> createState() => _OutOfWaterTimerState();
}

class _OutOfWaterTimerState extends State<OutOfWaterTimer> {
  final _watch = Stopwatch()..start();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _update());
  }

  void _update() {
    if (!mounted) return;
    setState(() => widget.controller.outOfWaterS = _watch.elapsed.inSeconds);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.controller.outOfWaterS ?? 0;
    final running = _watch.isRunning;
    final scheme = Theme.of(context).colorScheme;
    final color = !running
        ? scheme.primary
        : s >= 120
        ? scheme.error
        : s >= 60
        ? Colors.orange.shade700
        : scheme.primary;
    final time = '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    return Card(
      child: ListTile(
        leading: Icon(
          running ? Icons.timer_outlined : Icons.water,
          color: color,
        ),
        title: Text(
          running
              ? trf('Mimo vody {0}', [time])
              : trf('Vo vode po {0}', [time]),
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
          semanticsLabel: running
              ? trf('Ryba je mimo vody {0} minút {1} sekúnd', [s ~/ 60, s % 60])
              : null,
        ),
        subtitle: Text(
          running
              ? (s >= 60
                    ? tr('Polej rybu vodou a fotku dokonči neskôr.')
                    : tr('Fotka, váha a hneď späť. Zvyšok doplníš potom.'))
              : tr('Čas sa uloží k úlovku.'),
        ),
        trailing: running
            ? FilledButton.tonal(
                onPressed: () {
                  _watch.stop();
                  _update();
                },
                child: Text(tr('Je vo vode')),
              )
            : TextButton(
                onPressed: () {
                  _watch
                    ..reset()
                    ..start();
                  _update();
                },
                child: Text(tr('Znova')),
              ),
      ),
    );
  }
}

/// Riadok s počasím: teplota, tlak a jeho trend, vietor, mesiac.
class WeatherSummary extends StatelessWidget {
  const WeatherSummary(this.weather, {super.key, this.dense = false});
  final Weather weather;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final w = weather;
    String n(double v, [int d = 0]) =>
        v.toStringAsFixed(d).replaceAll('.', ',');
    final trend = switch (w.pressureTrend) {
      null => '',
      < -1 => ' ↓',
      > 1 => ' ↑',
      _ => ' →',
    };
    final items = <(IconData, String)>[
      (Icons.thermostat, '${n(w.tempC)} °C'),
      (Icons.speed, '${n(w.pressureHpa)} hPa$trend'),
      if (w.windKmh != null)
        (Icons.air, '${n(w.windKmh!)} km/h ${w.windDirLabel}'.trim()),
      if (w.cloudPct != null) (Icons.cloud_outlined, '${n(w.cloudPct!)} %'),
      (Icons.nightlight_round, w.moonLabel),
    ];
    final style = Theme.of(context).textTheme.bodySmall;
    return Wrap(
      spacing: dense ? 10 : 14,
      runSpacing: 6,
      children: [
        for (final (icon, text) in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16),
              const SizedBox(width: 4),
              Text(text, style: style),
            ],
          ),
      ],
    );
  }
}
