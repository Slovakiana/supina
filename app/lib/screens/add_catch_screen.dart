import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app_scope.dart';
import '../models.dart';
import '../widgets/catch_tile.dart';
import 'camera_screen.dart';
import 'fish_screen.dart';
import 'waters_screen.dart';

/// Údaje o úlovku zadané pred rozpoznaním.
class CatchDraft {
  CatchDraft({
    required this.photoPath,
    required this.waterId,
    required this.species,
    required this.side,
    this.weightKg,
    this.lengthCm,
  });
  final String photoPath;
  final String waterId;
  final String species;
  final FishSide side;
  final double? weightKg;
  final double? lengthCm;
}

class AddCatchScreen extends StatefulWidget {
  const AddCatchScreen({super.key});

  @override
  State<AddCatchScreen> createState() => _AddCatchScreenState();
}

class _AddCatchScreenState extends State<AddCatchScreen> {
  final _picker = ImagePicker();
  final _weight = TextEditingController();
  final _length = TextEditingController();
  String? _photoPath;
  String? _waterId;
  String _species = fishSpecies.first;
  FishSide _side = FishSide.left;
  bool _busy = false;

  @override
  void dispose() {
    _weight.dispose();
    _length.dispose();
    super.dispose();
  }

  double? _num(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  Future<void> _pickFromGallery() async {
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 2400,
      imageQuality: 90,
    );
    if (file != null) setState(() => _photoPath = file.path);
  }

  Future<void> _shoot() async {
    final shot = await Navigator.of(context).push<CapturedPhoto>(
      MaterialPageRoute(builder: (_) => CameraScreen(initialSide: _side)),
    );
    if (shot != null) {
      setState(() {
        _photoPath = shot.path;
        _side = shot.side;
      });
    }
  }

  Future<void> _recognize() async {
    final repo = AppScope.of(context);
    final draft = CatchDraft(
      photoPath: _photoPath!,
      waterId: _waterId!,
      species: _species,
      side: _side,
      weightKg: _num(_weight),
      lengthCm: _num(_length),
    );
    setState(() => _busy = true);
    final matches = await repo.findMatches(
      photoPath: draft.photoPath,
      waterId: draft.waterId,
      species: draft.species,
      side: draft.side,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MatchScreen(draft: draft, matches: matches),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final ready = _photoPath != null && _waterId != null && !_busy;
    return Scaffold(
      appBar: AppBar(title: const Text('Nový úlovok')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _PhotoTips(),
          const SizedBox(height: 12),
          if (_photoPath != null) ...[
            Center(child: CatchPhoto(path: _photoPath, size: 220)),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _shoot,
                  icon: const Icon(Icons.photo_camera),
                  label: const Text('Odfotiť'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickFromGallery,
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Z galérie'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey(_waterId),
                  initialValue: _waterId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Revír',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final w in repo.waters)
                      DropdownMenuItem(
                        value: w.id,
                        child: Text(
                          '${w.name} (${w.type.label})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _waterId = v),
                ),
              ),
              IconButton(
                tooltip: 'Pridať revír',
                icon: const Icon(Icons.add_location_alt),
                onPressed: () async {
                  final w = await showAddWaterDialog(context);
                  if (w != null) setState(() => _waterId = w.id);
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _species,
            decoration: const InputDecoration(
              labelText: 'Druh',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final s in fishSpecies)
                DropdownMenuItem(value: s, child: Text(s)),
            ],
            onChanged: (v) => setState(() => _species = v!),
          ),
          const SizedBox(height: 12),
          SegmentedButton<FishSide>(
            segments: [
              for (final s in FishSide.values)
                ButtonSegment(value: s, label: Text(s.label)),
            ],
            selected: {_side},
            onSelectionChanged: (v) => setState(() => _side = v.first),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _weight,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Váha (kg)',
                    border: OutlineInputBorder(),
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
                    labelText: 'Dĺžka (cm)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: ready ? _recognize : null,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.search),
            label: Text(_busy ? 'Hľadám zhodu…' : 'Rozpoznať rybu'),
          ),
        ],
      ),
    );
  }
}

class _PhotoTips extends StatelessWidget {
  const _PhotoTips();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ako odfotiť rybu',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            const Text(
              '• celý bok ryby od hlavy po chvost\n'
              '• fotiť kolmo zboku, nie zošikma\n'
              '• bez prstov a podložky cez šupiny\n'
              '• vyber, ktorý bok je na fotke',
            ),
          ],
        ),
      ),
    );
  }
}

/// Výsledok rozpoznania: rybár potvrdí zhodu alebo zapíše novú rybu.
class MatchScreen extends StatefulWidget {
  const MatchScreen({super.key, required this.draft, required this.matches});
  final CatchDraft draft;
  final List<MatchCandidate> matches;

  @override
  State<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends State<MatchScreen> {
  bool _saving = false;

  void _openFish(String fishId) {
    final nav = Navigator.of(context);
    nav.popUntil((r) => r.isFirst);
    nav.push(
      MaterialPageRoute<void>(builder: (_) => FishScreen(fishId: fishId)),
    );
  }

  /// Spustí uloženie, pri chybe ukáže hlásenie a odomkne obrazovku.
  Future<void> _save(Future<String> Function() action) async {
    setState(() => _saving = true);
    try {
      final fishId = await action();
      if (mounted) _openFish(fishId);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Úlovok sa nepodarilo uložiť: $e')),
      );
    }
  }

  Future<void> _confirm(Fish fish) {
    final d = widget.draft;
    final repo = AppScope.of(context);
    return _save(() async {
      await repo.addCatch(
        fishId: fish.id,
        side: d.side,
        photoPath: d.photoPath,
        weightKg: d.weightKg,
        lengthCm: d.lengthCm,
      );
      return fish.id;
    });
  }

  Future<void> _newFish() async {
    final repo = AppScope.of(context);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NameDialog(),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final d = widget.draft;
    await _save(() async {
      final fish = await repo.addNewFish(
        name: name,
        species: d.species,
        waterId: d.waterId,
        side: d.side,
        photoPath: d.photoPath,
        weightKg: d.weightKg,
        lengthCm: d.lengthCm,
      );
      return fish.id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Je to niektorá z nich?')),
      body: AbsorbPointer(
        absorbing: _saving,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(child: CatchPhoto(path: widget.draft.photoPath, size: 160)),
            const SizedBox(height: 16),
            if (widget.matches.isEmpty)
              const Text(
                'V tomto revíri sme takú rybu ešte nevideli. '
                'Možno si ju chytil ako prvý!',
              )
            else
              for (final m in widget.matches)
                Card(
                  child: ListTile(
                    leading: CatchPhoto(
                      path: repo
                          .catchesOfFish(m.fish.id)
                          .firstOrNull
                          ?.photoPath,
                    ),
                    title: Text(m.fish.name),
                    subtitle: Text(
                      'Zhoda ${(m.score * 100).round()} % · '
                      'chytená ${repo.catchesOfFish(m.fish.id).length}×',
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: () => _confirm(m.fish),
                      child: const Text('To je ona'),
                    ),
                  ),
                ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _newFish,
              icon: const Icon(Icons.fiber_new),
              label: const Text('Nová ryba – pomenujem ju'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Si prvý, kto ju chytil!'),
      content: TextField(
        controller: _c,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Meno ryby'),
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Zrušiť'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _c.text.trim()),
          child: const Text('Pomenovať'),
        ),
      ],
    );
  }
}
