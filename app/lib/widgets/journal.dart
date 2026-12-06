import 'package:material_ui/material_ui.dart';

import '../models.dart';

/// Polia rybárskeho denníka (nástraha, montáž, hĺbka, pustená späť).
class JournalController {
  JournalController([CatchExtras e = const CatchExtras()])
    : bait = TextEditingController(text: e.bait ?? ''),
      rig = TextEditingController(text: e.rig ?? ''),
      depth = TextEditingController(
        text: e.depthM == null ? '' : _fmt(e.depthM!),
      ),
      released = e.released,
      weather = e.weather;

  final TextEditingController bait;
  final TextEditingController rig;
  final TextEditingController depth;
  bool? released;
  Weather? weather;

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
  );

  void dispose() {
    bait.dispose();
    rig.dispose();
    depth.dispose();
  }
}

/// Časté nástrahy a montáže kaprárov (návrhy pri písaní).
const baitSuggestions = [
  'Boilie',
  'Pop-up',
  'Wafter',
  'Kukurica',
  'Tigrí orech',
  'Pelety',
  'Partikel',
];
const rigSuggestions = [
  'Method feeder',
  'Chod',
  'Ronnie rig',
  'Hair rig',
  'Zig rig',
  'PVA vrecko',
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
          decoration: const InputDecoration(
            labelText: 'Nástraha',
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
          decoration: const InputDecoration(
            labelText: 'Montáž',
            prefixIcon: Icon(Icons.phishing),
            counterText: '',
          ),
        ),
        _suggest(j.rig, rigSuggestions),
        const SizedBox(height: 12),
        TextField(
          controller: j.depth,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Hĺbka',
            suffixText: 'm',
            prefixIcon: Icon(Icons.water),
          ),
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.waves),
          title: const Text('Pustená späť'),
          value: j.released ?? false,
          onChanged: (v) => setState(() => j.released = v),
        ),
      ],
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
