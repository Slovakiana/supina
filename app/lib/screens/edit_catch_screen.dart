import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/weather.dart';
import '../widgets/journal.dart';
import '../widgets/ui.dart';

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
        const SnackBar(
          content: Text('Počasie sa nepodarilo zistiť (poloha alebo signál).'),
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
    _weight = TextEditingController(text: _fmt(c.weightKg, 2));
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
    final w = _num(_weight), l = _num(_length);
    if ((w != null && (w <= 0 || w >= 200)) ||
        (l != null && (l <= 0 || l >= 400))) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Skontroluj váhu a dĺžku.')));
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Zmeny sa nepodarilo uložiť: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final weather = _journal.weather;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Upraviť úlovok'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('Uložiť'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const SectionHeader('Miery a poznámka'),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _weight,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Váha',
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
                  decoration: const InputDecoration(
                    labelText: 'Dĺžka',
                    suffixText: 'cm',
                    prefixIcon: Icon(Icons.straighten),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLength: 500,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Poznámka',
              prefixIcon: Icon(Icons.notes),
            ),
          ),
          const SectionHeader('Denník'),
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
                label: const Text('Doplniť počasie z času úlovku'),
              ),
            ),
            const SizedBox(height: 12),
          ],
          JournalFields(controller: _journal),
          const SectionHeader('Starostlivosť o rybu'),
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
            title: const Text('Len pre mňa'),
            subtitle: const Text('Ostatní rybári úlovok neuvidia.'),
            value: _private,
            onChanged: (v) => setState(() => _private = v),
          ),
        ],
      ),
    );
  }
}
