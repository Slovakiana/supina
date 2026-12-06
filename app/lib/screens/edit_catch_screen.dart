import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/weather.dart';
import '../widgets/journal.dart';
import '../widgets/ui.dart';
import '../l10n.dart';

/// Úprava vlastného úlovku: miery, poznámka a denník.
class EditCatchScreen extends StatefulWidget {
  const EditCatchScreen({super.key, required this.catchId});
  final String catchId;

  @override
  State<EditCatchScreen> createState() => _EditCatchScreenState();
}

class _EditCatchScreenState extends State<EditCatchScreen> {
  late final TextEditingController _weight;
  late final TextEditingController _length;
  late final TextEditingController _note;
  late final JournalController _journal;
  bool _init = false;
  bool _private = false;
  bool _saving = false;
  bool _weatherBusy = false;
  DateTime? _caughtAt;

  /// Počasie sa dá dohľadať najviac 90 dní dozadu.
  bool get _canBackfill =>
      _caughtAt != null &&
      DateTime.now().difference(_caughtAt!) < const Duration(days: 90);

  /// Počasie pre úlovok bez neho: miesto podľa telefónu (rybár je zvyčajne
  /// ešte pri vode alebo blízko), čas podľa úlovku.
  Future<void> _backfillWeather() async {
    setState(() => _weatherBusy = true);
    const svc = WeatherService();
    final place = (await svc.currentWithPlace()).place;
    final w = place == null ? null : await svc.at(place, _caughtAt!);
    if (!mounted) return;
    setState(() {
      _weatherBusy = false;
      if (w != null) _journal.weather = w;
    });
    if (w == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Počasie sa nepodarilo zistiť (poloha alebo signál).'),
          ),
        ),
      );
    }
  }

  static String _fmt(double? v, int d) =>
      v == null ? '' : v.toStringAsFixed(d).replaceAll('.', ',');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final c = AppScope.of(context).catchById(widget.catchId)!;
    // Vo vaku: v poli je údaj z váhy (ryba + vak), uloží sa čistá váha.
    final sling = c.extras.slingKg;
    _weight = TextEditingController(
      text: _fmt(
        c.weightKg == null || sling == null ? c.weightKg : c.weightKg! + sling,
        2,
      ),
    );
    _length = TextEditingController(text: _fmt(c.lengthCm, 1));
    _note = TextEditingController(text: c.note ?? '');
    _journal = JournalController(c.extras);
    _private = c.isPrivate;
    _caughtAt = c.caughtAt;
  }

  @override
  void dispose() {
    _weight.dispose();
    _length.dispose();
    _note.dispose();
    _journal.dispose();
    super.dispose();
  }

  double? _num(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  Future<void> _save() async {
    final w = _journal.netWeight(_num(_weight)), l = _num(_length);
    if ((w != null && (w <= 0 || w >= 200)) ||
        (l != null && (l <= 0 || l >= 400))) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr('Skontroluj váhu a dĺžku.'))));
      return;
    }
    setState(() => _saving = true);
    final nav = Navigator.of(context);
    try {
      final note = _note.text.trim();
      await AppScope.of(context).updateCatch(
        widget.catchId,
        weightKg: w,
        lengthCm: l,
        note: note.isEmpty ? null : note,
        extras: _journal.value,
        isPrivate: _private,
      );
      nav.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trf('Zmeny sa nepodarilo uložiť: {0}', [e]))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final weather = _journal.weather;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Upraviť úlovok')),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(tr('Uložiť')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SectionHeader(tr('Miery a poznámka')),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _weight,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: tr('Váha'),
                    suffixText: 'kg',
                    prefixIcon: Icon(Icons.scale),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _length,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: tr('Dĺžka'),
                    suffixText: 'cm',
                    prefixIcon: Icon(Icons.straighten),
                  ),
                ),
              ),
            ],
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: const Icon(Icons.shopping_bag_outlined),
            title: Text(tr('Vážiaci vak, odhad váhy')),
            childrenPadding: const EdgeInsets.only(bottom: 8),
            children: [WeighingFields(controller: _journal, weight: _weight)],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLength: 500,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: tr('Poznámka'),
              prefixIcon: Icon(Icons.notes),
            ),
          ),
          SectionHeader(tr('Denník')),
          if (weather != null) ...[
            WeatherSummary(weather),
            const SizedBox(height: 12),
          ] else if (_canBackfill) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _weatherBusy ? null : _backfillWeather,
                icon: _weatherBusy
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_download_outlined),
                label: Text(tr('Doplniť počasie z času úlovku')),
              ),
            ),
            const SizedBox(height: 12),
          ],
          JournalFields(
            controller: _journal,
            history: [
              for (final c in AppScope.of(
                context,
              ).catchesOfAngler(AppScope.of(context).currentAngler?.id ?? ''))
                if (c.id != widget.catchId) c.extras,
            ],
          ),
          SectionHeader(tr('Starostlivosť o rybu')),
          if (_journal.outOfWaterS case final s?)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'Mimo vody ${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
              ),
            ),
          FishCareFields(controller: _journal),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: Icon(_private ? Icons.lock : Icons.public),
            title: Text(tr('Len pre mňa')),
            subtitle: Text(tr('Ostatní rybári úlovok neuvidia.')),
            value: _private,
            onChanged: (v) => setState(() => _private = v),
          ),
        ],
      ),
    );
  }
}
