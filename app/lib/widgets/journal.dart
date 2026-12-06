import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../l10n.dart';

/// Polia rybárskeho denníka (nástraha, montáž, hĺbka, pustená späť).
class JournalController {
  JournalController([CatchExtras e = const CatchExtras()])
    : bait = TextEditingController(text: e.bait ?? ''),
      rig = TextEditingController(text: e.rig ?? ''),
      depth = TextEditingController(
        text: e.depthM == null ? '' : _fmt(e.depthM!),
      ),
      injury = TextEditingController(text: e.injury ?? ''),
      released = e.released,
      treated = e.treated,
      outOfWaterS = e.outOfWaterS,
      _details = e.details,
      weather = e.weather;

  final TextEditingController bait;
  final TextEditingController rig;
  final TextEditingController depth;
  final TextEditingController injury;
  bool? released;
  bool? treated;
  int? outOfWaterS;
  Weather? weather;

  /// Pôvodné ďalšie údaje (aby sa neznáme kľúče pri úprave nestratili).
  final Map<String, dynamic> _details;

  static String _fmt(double v) =>
      v.toStringAsFixed(v % 1 == 0 ? 0 : 1).replaceAll('.', ',');

  static String? _text(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  CatchExtras get value => CatchExtras(
    bait: _text(bait),
    rig: _text(rig),
    depthM: double.tryParse(depth.text.trim().replaceAll(',', '.')),
    released: released,
    weather: weather,
    details: {
      ..._details,
      'out_of_water_s': outOfWaterS,
      'treated': treated,
      'injury': _text(injury),
    }..removeWhere((_, v) => v == null),
  );

  void dispose() {
    bait.dispose();
    rig.dispose();
    depth.dispose();
    injury.dispose();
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
  tr('PVA vrecko'),
];

class JournalFields extends StatefulWidget {
  const JournalFields({super.key, required this.controller});
  final JournalController controller;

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

  @override
  Widget build(BuildContext context) {
    final j = widget.controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: j.bait,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: tr('Nástraha'),
            prefixIcon: Icon(Icons.set_meal_outlined),
            counterText: '',
          ),
        ),
        _suggest(j.bait, baitSuggestions),
        const SizedBox(height: 12),
        TextField(
          controller: j.rig,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: tr('Montáž'),
            prefixIcon: Icon(Icons.phishing),
            counterText: '',
          ),
        ),
        _suggest(j.rig, rigSuggestions),
        const SizedBox(height: 12),
        TextField(
          controller: j.depth,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: tr('Hĺbka'),
            suffixText: 'm',
            prefixIcon: Icon(Icons.water),
          ),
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
