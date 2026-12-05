import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../models.dart';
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

/// Zoznam známych rýb v revíri.
class WaterScreen extends StatelessWidget {
  const WaterScreen({super.key, required this.waterId});
  final String waterId;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final water = repo.waterById(waterId);
    final fish = repo.fishInWater(waterId);
    return Scaffold(
      appBar: AppBar(title: Text(water.name)),
      body: fish.isEmpty
          ? const Center(
              child: Text('V tomto revíri zatiaľ nikto nič nechytil.'),
            )
          : ListView(
              children: [
                for (final f in fish)
                  Builder(
                    builder: (context) {
                      final catches = repo.catchesOfFish(f.id);
                      return ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.set_meal),
                        ),
                        title: Text(f.name),
                        subtitle: Text(
                          '${f.species} · chytená ${catches.length}×',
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
