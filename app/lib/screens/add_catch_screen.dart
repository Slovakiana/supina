import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/offline_queue.dart';
import '../data/photo_upload.dart';
import '../data/photo_quality.dart';
import '../data/stats.dart';
import '../data/weather.dart';
import '../models.dart';
import '../widgets/catch_tile.dart';
import '../widgets/journal.dart';
import '../widgets/ui.dart';
import 'camera_screen.dart';
import 'fish_screen.dart';
import 'waters_screen.dart';
import '../l10n.dart';

/// Údaje o úlovku zadané pred rozpoznaním.
class CatchDraft {
  CatchDraft({
    required this.photoPath,
    required this.waterId,
    required this.species,
    required this.side,
    this.weightKg,
    this.lengthCm,
    this.note,
    this.extras = const CatchExtras(),
    this.isPrivate = false,
    this.place,
    this.publicPhotoPath,
    DateTime? caughtAt,
    String? catchId,
  }) : caughtAt = caughtAt ?? DateTime.now(),
       catchId = catchId ?? newId();
  final String photoPath;
  final String waterId;
  final String species;
  final FishSide side;
  final double? weightKg;
  final double? lengthCm;
  final String? note;
  final CatchExtras extras;

  /// Čas úlovku (aj keď sa odošle neskôr, bez signálu).
  final DateTime caughtAt;

  /// ID úlovku vytvorené v telefóne: rovnaké pri každom pokuse o odoslanie.
  final String catchId;

  /// Len pre mňa: ostatní úlovok neuvidia.
  final bool isPrivate;

  /// Približné miesto, len na doplnenie počasia neskôr (nie na server).
  final Place? place;

  /// Fotka na zverejnenie (s rozmazaným pozadím); inak [photoPath].
  /// Mozog porovnáva vždy originál.
  final String? publicPhotoPath;

  String get uploadPath => publicPhotoPath ?? photoPath;

  /// Úlovok do fronty, keď nie je signál.
  PendingCatch pending({String? fishId, String? newFishName}) => PendingCatch(
    id: catchId,
    caughtAt: caughtAt,
    photoPath: uploadPath,
    waterId: waterId,
    species: species,
    side: side,
    fishId: fishId,
    newFishName: newFishName,
    weightKg: weightKg,
    lengthCm: lengthCm,
    note: note,
    extras: extras,
    isPrivate: isPrivate,
    place: place,
  );
}

/// Výber revíru (alebo pridanie nového). Vráti ID revíru.
Future<String?> showWaterPicker(BuildContext context, {String? selected}) {
  final repo = AppScope.of(context);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                tr('Kde si ju chytil?'),
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
            ),
            for (final w in repo.waters)
              ListTile(
                leading: Icon(
                  w.type == WaterType.private ? Icons.lock : Icons.groups,
                ),
                title: Text(w.name),
                subtitle: Text(
                  [
                    w.type.label,
                    if (w.location.isNotEmpty) w.location,
                  ].join(' · '),
                ),
                trailing: w.id == selected ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(ctx, w.id),
              ),
            ListTile(
              leading: const Icon(Icons.add_location_alt),
              title: Text(tr('Pridať nový revír')),
              onTap: () async {
                final w = await showAddWaterDialog(ctx);
                if (w != null && ctx.mounted) Navigator.pop(ctx, w.id);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

class AddCatchScreen extends StatefulWidget {
  const AddCatchScreen({
    super.key,
    this.startCamera = false,
    this.initialWaterId,
  });

  /// Predvolený revír (napr. z prvých krokov).
  final String? initialWaterId;

  /// Hneď otvoriť foťák (rýchly záznam z hlavného tlačidla).
  final bool startCamera;

  @override
  State<AddCatchScreen> createState() => _AddCatchScreenState();
}

class _AddCatchScreenState extends State<AddCatchScreen> {
  final _picker = ImagePicker();
  final _weight = TextEditingController();
  final _length = TextEditingController();
  final _note = TextEditingController();
  String? _photoPath;
  String? _waterId;
  String _species = fishSpecies.first;
  FishSide _side = FishSide.left;
  bool _busy = false;
  bool _defaultsSet = false;
  // Kaprári väčšinou púšťajú: predvolene „pustená späť“.
  final _journal = JournalController(const CatchExtras(released: true));
  Place? _place;
  bool _private = false;
  PhotoQuality? _quality;
  bool _weatherLoading = true;
  bool _blur = true;
  Future<String>? _blurJob;
  String? _blurredPath;
  double? _blurAspect;
  bool _blurBusy = false;

  /// Stred ostrej časti (0–1) a jej veľkosť; ťuknutím na rybu v náhľade.
  Offset _focus = const Offset(0.5, 0.5);
  double _focusSize = 1;

  @override
  void initState() {
    super.initState();
    blurBackgroundDefault().then((v) {
      if (mounted) setState(() => _blur = v);
      _startBlur();
    });
    // Počasie k úlovku (približná poloha, neukladá sa).
    // Miesto si appka zapamätá aj bez signálu a počasie doplní neskôr.
    const WeatherService().currentWithPlace().then((r) {
      if (!mounted) return;
      setState(() {
        _journal.weather = r.weather;
        _place = r.place;
        _weatherLoading = false;
      });
    });
    if (widget.startCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _shoot();
      });
    }
  }

  /// Rozpísaný úlovok (je čo stratiť pri návrate späť).
  bool get _dirty =>
      _photoPath != null ||
      _weight.text.isNotEmpty ||
      _length.text.isNotEmpty ||
      _note.text.isNotEmpty;

  /// Moje predchádzajúce zápisy (návrhy nástrahy, montáže, miesta).
  List<CatchExtras> _history() {
    final repo = AppScope.of(context);
    final me = repo.currentAngler;
    if (me == null) return const [];
    return [for (final c in repo.catchesOfAngler(me.id)) c.extras];
  }

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Zahodiť úlovok?')),
        content: Text(tr('Fotka a zadané údaje sa neuložia.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Pokračovať')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Zahodiť')),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  /// Pripraví kópiu s rozmazaným pozadím (na náhľad aj na zverejnenie).
  void _startBlur() {
    final path = _photoPath;
    if (!_blur || path == null || _blurJob != null) return;
    final job = blurBackground(
      path,
      cx: _focus.dx,
      cy: _focus.dy,
      size: _focusSize,
    );
    _blurJob = job;
    setState(() => _blurBusy = true);
    job.then(
      (p) async {
        final aspect = await _aspectOf(p);
        if (!mounted || _photoPath != path || _blurJob != job) return;
        setState(() {
          _blurredPath = p;
          _blurAspect = aspect;
          _blurBusy = false;
        });
      },
      onError: (_) {
        if (mounted && _blurJob == job) setState(() => _blurBusy = false);
      },
    );
  }

  /// Ťuknutie na rybu v náhľade: ostrá časť sa presunie tam.
  void _moveFocus(Offset at) {
    setState(() {
      _focus = Offset(at.dx.clamp(0.0, 1.0), at.dy.clamp(0.0, 1.0));
      _blurJob = null;
    });
    _startBlur();
  }

  /// Pomer strán fotky (šírka / výška) po otočení podľa EXIF.
  Future<double?> _aspectOf(String path) async {
    final completer = Completer<double?>();
    final stream = FileImage(File(path)).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        completer.complete(info.image.width / info.image.height);
        stream.removeListener(listener);
      },
      onError: (_, _) {
        completer.complete(null);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return completer.future;
  }

  Future<void> _setPhoto(String path) async {
    setState(() {
      _photoPath = path;
      _quality = null;
      _blurJob = null;
      _blurredPath = null;
      _blurAspect = null;
      _focus = const Offset(0.5, 0.5);
      _focusSize = 1;
    });
    _startBlur();
    final q = await checkPhoto(path);
    if (mounted && _photoPath == path) setState(() => _quality = q);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_defaultsSet) return;
    _defaultsSet = true;
    // Predvyplní revír a druh podľa posledného vlastného úlovku.
    final repo = AppScope.of(context);
    if (widget.initialWaterId case final w?
        when repo.waters.any((x) => x.id == w)) {
      _waterId = w;
      return;
    }
    final me = repo.currentAngler;
    final last = me == null ? null : repo.catchesOfAngler(me.id).firstOrNull;
    final lastFish = last == null ? null : repo.maybeFish(last.fishId);
    if (lastFish != null) {
      _waterId = lastFish.waterId;
      _species = lastFish.species;
    } else if (repo.waters.length == 1) {
      _waterId = repo.waters.single.id;
    }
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

  Future<void> _pickFromGallery() async {
    // Bez zmenšenia: originál má EXIF s dátumom (a miestom) úlovku.
    // Pred nahratím sa fotka aj tak zmenší a EXIF sa odstráni.
    final file = await _picker.pickImage(source: ImageSource.gallery);
    if (file == null) return;
    await _setPhoto(file.path);
    final meta = await readPhotoMeta(file.path);
    final taken = meta.takenAt;
    if (!mounted || taken == null) return;
    if (DateTime.now().difference(taken) < const Duration(hours: 2)) return;
    // Starší úlovok: dátum z fotky, počasie z toho dňa (ak má fotka miesto).
    final place = meta.lat == null || meta.lon == null
        ? null
        : Place.coarse(meta.lat!, meta.lon!);
    setState(() {
      _caughtAt = taken;
      _place = place;
      _journal.weather = null;
      _weatherLoading = place != null;
    });
    if (place == null) return;
    Weather? w;
    try {
      w = await const WeatherService().at(place, taken);
    } on Exception {
      w = null;
    }
    if (!mounted || _caughtAt != taken) return;
    setState(() {
      _journal.weather = w;
      _weatherLoading = false;
    });
  }

  /// Úlovok z minulosti (z galérie); null = práve teraz.
  DateTime? _caughtAt;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final current = _caughtAt ?? now;
    final d = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(1990),
      lastDate: now,
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (!mounted) return;
    final picked = DateTime(
      d.year,
      d.month,
      d.day,
      t?.hour ?? current.hour,
      t?.minute ?? current.minute,
    );
    final when = picked.isAfter(now) ? now : picked;
    setState(() => _caughtAt = when);
    // Počasie zo zvoleného času (to súčasné by k nemu nesedelo).
    if (now.difference(when) < const Duration(hours: 2)) return;
    final place = _place;
    setState(() {
      _journal.weather = null;
      _weatherLoading = place != null;
    });
    if (place == null) return;
    Weather? w;
    try {
      w = await const WeatherService().at(place, when);
    } on Exception {
      w = null;
    }
    if (!mounted || _caughtAt != when) return;
    setState(() {
      _journal.weather = w;
      _weatherLoading = false;
    });
  }

  Future<void> _shoot() async {
    final shot = await Navigator.of(context).push<CapturedPhoto>(
      MaterialPageRoute(builder: (_) => CameraScreen(initialSide: _side)),
    );
    if (shot != null) {
      setState(() => _side = shot.side);
      await _setPhoto(shot.path);
    }
  }

  Future<void> _chooseWater() async {
    final picked = await showWaterPicker(context, selected: _waterId);
    if (picked != null) setState(() => _waterId = picked);
  }

  Future<void> _recognize() async {
    final repo = AppScope.of(context);
    final note = _note.text.trim();
    setState(() => _busy = true);
    String? public;
    if (_blur) {
      _startBlur();
      try {
        public = await _blurJob;
      } catch (_) {
        public = null; // rozmazanie zlyhalo: pošle sa originál bez metadát
      }
      if (!mounted) return;
    }
    final draft = CatchDraft(
      publicPhotoPath: public,
      photoPath: _photoPath!,
      waterId: _waterId!,
      species: _species,
      side: _side,
      weightKg: _journal.netWeight(_num(_weight)),
      lengthCm: _num(_length),
      note: note.isEmpty ? null : note,
      extras: _journal.value,
      isPrivate: _private,
      place: _place,
      caughtAt: _caughtAt,
    );
    setState(() => _busy = true);
    try {
      final result = await repo.findMatches(
        photoPath: draft.photoPath,
        waterId: draft.waterId,
        species: draft.species,
        side: draft.side,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MatchScreen(draft: draft, result: result),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final water = _waterId == null ? null : repo.waterById(_waterId!);
    final missing = [
      if (_photoPath == null) tr('fotku'),
      if (_waterId == null) tr('revír'),
    ];
    final ready = missing.isEmpty && !_busy;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(tr('Nový úlovok'))),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (_caughtAt == null) ...[
              OutOfWaterTimer(controller: _journal),
              const SizedBox(height: 8),
            ],
            // Fotka
            _PhotoPicker(
              path: _blur ? (_blurredPath ?? _photoPath) : _photoPath,
              aspect: _blur && _blurredPath != null ? _blurAspect : null,
              onTapPhoto: _blur && _blurredPath != null ? _moveFocus : null,
              busy: _blur && _blurBusy,
              onShoot: _shoot,
              onGallery: _pickFromGallery,
            ),
            if (_quality case final q? when !q.ok)
              _QualityWarning(problems: q.problems, onRetake: _shoot),
            if (_blur && _blurredPath != null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: Text(
                  tr(
                    'Pozadie je rozmazané. Ak ryba nie je ostrá, ťukni na ňu '
                    'v náhľade alebo zväčši ostrú časť.',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Row(
                children: [
                  const Icon(Icons.center_focus_strong, size: 20),
                  Expanded(
                    child: Slider(
                      value: _focusSize,
                      min: 0.6,
                      max: 1.6,
                      label: tr('Veľkosť ostrej časti'),
                      onChanged: (v) => setState(() => _focusSize = v),
                      onChangeEnd: (_) {
                        setState(() => _blurJob = null);
                        _startBlur();
                      },
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            SegmentedButton<FishSide>(
              segments: [
                ButtonSegment(
                  value: FishSide.left,
                  label: Text(tr('Ľavý bok')),
                  icon: Icon(Icons.west),
                ),
                ButtonSegment(
                  value: FishSide.right,
                  label: Text(tr('Pravý bok')),
                  icon: Icon(Icons.east),
                ),
              ],
              selected: {_side},
              onSelectionChanged: (v) => setState(() => _side = v.first),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(
                tr('Ľavý bok = hlava ryby na fotke vľavo.'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _weight,
                    onChanged: (_) => setState(() {}),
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
                    onChanged: (_) => setState(() {}),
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
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text(
                _caughtAt == null
                    ? tr('Práve teraz')
                    : DateFormat(
                        'd. M. yyyy, H:mm',
                        dateLocale,
                      ).format(_caughtAt!),
              ),
              subtitle: Text(
                _caughtAt == null
                    ? tr('Starší úlovok? Zmeň dátum.')
                    : tr('Dátum úlovku (z fotky alebo zadaný)'),
              ),
              trailing: const Icon(Icons.edit_calendar),
              onTap: _pickDate,
            ),

            SectionHeader(tr('Revír a druh')),
            Card(
              child: ListTile(
                leading: Icon(
                  water == null
                      ? Icons.place_outlined
                      : water.type == WaterType.private
                      ? Icons.lock
                      : Icons.groups,
                ),
                title: Text(water?.name ?? tr('Vyber revír')),
                subtitle: Text(water?.type.label ?? tr('Kde si ju chytil?')),
                trailing: const Icon(Icons.unfold_more),
                onTap: _chooseWater,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in fishSpecies)
                  ChoiceChip(
                    label: Text(speciesLabel(s)),
                    selected: _species == s,
                    onSelected: (_) => setState(() => _species = s),
                  ),
              ],
            ),
            if (water?.ruleWarning(_species, _num(_length)) case final w?)
              _Hint(icon: Icons.warning_amber_rounded, text: w, error: true),
            if (water?.rulesNote case final note? when note.isNotEmpty)
              _Hint(
                icon: Icons.gavel,
                text: trf('Pravidlá revíru: {0}', [note]),
              ),

            SectionHeader(tr('Starostlivosť o rybu')),
            FishCareFields(controller: _journal),

            SectionHeader(tr('Denník')),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: switch ((_journal.weather, _weatherLoading)) {
                  (final w?, _) => WeatherSummary(w),
                  (null, true) => Row(
                    children: [
                      SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 12),
                      Text(tr('Zisťujem počasie…')),
                    ],
                  ),
                  (null, false) => Text(
                    _place != null
                        ? tr('Bez signálu: počasie sa doplní pri odoslaní.')
                        : tr(
                            'Počasie sa nepodarilo zistiť (poloha alebo signál).',
                          ),
                    style: theme.textTheme.bodySmall,
                  ),
                },
              ),
            ),
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              leading: const Icon(Icons.menu_book_outlined),
              title: Text(tr('Nástraha, montáž, hĺbka, poznámka')),
              subtitle: Text(tr('Ryba má prednosť: doplníš aj neskôr')),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              children: [
                JournalFields(controller: _journal, history: _history()),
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
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.blur_on),
              title: Text(tr('Rozmazať pozadie')),
              subtitle: Text(
                tr(
                  'Ryba ostane ostrá, okolie sa rozmaže, aby nebolo poznať '
                  'revír. Pozri náhľad hore.',
                ),
              ),
              value: _blur,
              onChanged: (v) {
                setState(() {
                  _blur = v;
                  _blurJob = null;
                });
                _startBlur();
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(_private ? Icons.lock : Icons.public),
              title: Text(tr('Len pre mňa')),
              subtitle: Text(
                _private
                    ? tr('Úlovok uvidíš len ty. Nikto nedostane upozornenie.')
                    : tr('Úlovok uvidia ostatní rybári v appke.'),
              ),
              value: _private,
              onChanged: (v) => setState(() => _private = v),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (missing.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      trf('Ešte pridaj {0}.', [missing.join(tr(' a '))]),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: ready ? _recognize : null,
                    icon: _busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.search),
                    label: Text(
                      _busy ? tr('Hľadám zhodu…') : tr('Rozpoznať rybu'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Upozornenie na zlú fotku (rozmazaná, odlesky, tma) s možnosťou fotiť
/// znova. Rybár môže pokračovať aj tak.
class _QualityWarning extends StatelessWidget {
  const _QualityWarning({required this.problems, required this.onRetake});
  final List<String> problems;
  final VoidCallback onRetake;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.warning_amber, color: scheme.onErrorContainer),
                const SizedBox(width: 8),
                Text(
                  tr('Mozog z tejto fotky rybu ťažko spozná'),
                  style: TextStyle(
                    color: scheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final p in problems)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• $p',
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onRetake,
                icon: const Icon(Icons.camera_alt),
                label: Text(tr('Odfotiť znova')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoPicker extends StatelessWidget {
  const _PhotoPicker({
    required this.path,
    required this.onShoot,
    required this.onGallery,
    this.aspect,
    this.onTapPhoto,
    this.busy = false,
  });
  final String? path;
  final VoidCallback onShoot;
  final VoidCallback onGallery;

  /// Pomer strán fotky: ak je zadaný, fotka sa ukáže celá (aby ťuknutie
  /// sedelo na miesto vo fotke).
  final double? aspect;

  /// Ťuknutie do fotky (poloha 0–1).
  final ValueChanged<Offset>? onTapPhoto;

  /// Pripravuje sa náhľad.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final p = path;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: p != null
            ? Stack(
                fit: StackFit.expand,
                children: [
                  if (aspect case final a? when onTapPhoto != null)
                    ColoredBox(
                      color: Colors.black,
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: a,
                          child: LayoutBuilder(
                            builder: (context, box) => GestureDetector(
                              onTapUp: (d) => onTapPhoto!(
                                Offset(
                                  d.localPosition.dx / box.maxWidth,
                                  d.localPosition.dy / box.maxHeight,
                                ),
                              ),
                              child: photoImage(p, fit: BoxFit.fill),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    photoImage(p),
                  if (busy)
                    const Positioned(
                      left: 12,
                      top: 12,
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: Row(
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: onGallery,
                          icon: const Icon(Icons.photo_library),
                          label: Text(tr('Galéria')),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: onShoot,
                          icon: const Icon(Icons.refresh),
                          label: Text(tr('Znova')),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : Material(
                color: scheme.surfaceContainerHigh,
                child: InkWell(
                  onTap: onShoot,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_a_photo, size: 56, color: scheme.primary),
                      const SizedBox(height: 12),
                      Text(
                        tr('Odfotiť rybu'),
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Text(
                          tr('Celý bok, kolmo zboku, bez prstov cez šupiny'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: onGallery,
                        icon: const Icon(Icons.photo_library),
                        label: Text(tr('Z galérie')),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

/// Výsledok rozpoznania: porovnanie fotiek a potvrdenie zhody alebo nová ryba.
class MatchScreen extends StatefulWidget {
  const MatchScreen({super.key, required this.draft, required this.result});
  final CatchDraft draft;
  final MatchResult result;

  @override
  State<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends State<MatchScreen> {
  final _pages = PageController(viewportFraction: 0.92);
  bool _saving = false;
  int _page = 0;

  /// Mozog povedal „nová ryba“, ale rybár si chce pozrieť najbližšie ryby.
  bool _showNearest = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _openFish(String fishId, String message) {
    HapticFeedback.mediumImpact();
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    nav.popUntil((r) => r.isFirst);
    nav.push(
      MaterialPageRoute<void>(builder: (_) => FishScreen(fishId: fishId)),
    );
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Spustí uloženie, pri chybe ukáže hlásenie a odomkne obrazovku.
  /// Bez signálu úlovok odloží do telefónu ([offline]) a odošle neskôr.
  Future<void> _save(
    Future<String> Function() action,
    String successMessage, {
    required PendingCatch offline,
  }) async {
    final repo = AppScope.of(context);
    setState(() => _saving = true);
    try {
      final fishId = await action();
      if (mounted) _openFish(fishId, successMessage);
    } catch (e) {
      if (!mounted) return;
      if (repo.isOfflineError(e)) {
        await repo.enqueue(offline);
        if (!mounted) return;
        HapticFeedback.mediumImpact();
        final messenger = ScaffoldMessenger.of(context);
        Navigator.of(context).popUntil((r) => r.isFirst);
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Nie je signál. Úlovok je uložený v telefóne a odošlem ho, '
                'keď bude spojenie.',
              ),
            ),
          ),
        );
        return;
      }
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trf('Úlovok sa nepodarilo uložiť: {0}', [e]))),
      );
    }
  }

  Future<void> _confirm(Fish fish) {
    final d = widget.draft;
    final repo = AppScope.of(context);
    return _save(
      () async {
        final c = await repo.addCatch(
          fishId: fish.id,
          side: d.side,
          photoPath: d.uploadPath,
          weightKg: d.weightKg,
          lengthCm: d.lengthCm,
          note: d.note,
          extras: d.extras,
          caughtAt: d.caughtAt,
          catchId: d.catchId,
          isPrivate: d.isPrivate,
        );
        await repo.recordMatchFeedback(
          result: widget.result,
          catchId: c.id,
          chosenFishId: fish.id,
          choseNew: false,
        );
        return fish.id;
      },
      trf('Úlovok zapísaný k rybe {0}', [fish.name]),
      offline: d.pending(fishId: fish.id),
    );
  }

  Future<void> _newFish() async {
    final repo = AppScope.of(context);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NameDialog(),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final d = widget.draft;
    await _save(
      () async {
        final fish = await repo.addNewFish(
          name: name,
          species: d.species,
          waterId: d.waterId,
          side: d.side,
          photoPath: d.uploadPath,
          weightKg: d.weightKg,
          lengthCm: d.lengthCm,
          note: d.note,
          extras: d.extras,
          caughtAt: d.caughtAt,
          catchId: d.catchId,
          isPrivate: d.isPrivate,
        );
        await repo.recordMatchFeedback(
          result: widget.result,
          catchId: repo.catchesOfFish(fish.id).firstOrNull?.id,
          chosenFishId: fish.id,
          choseNew: true,
        );
        return fish.id;
      },
      trf('Gratulujeme! {0} je tvoja ryba.', [name]),
      offline: d.pending(newFishName: name),
    );
  }

  /// Upozornenia ku kandidátovi: chytená len nedávno (pokoj pre rybu)
  /// a váha, ktorá nesedí s jej rastom.
  List<Widget> _candidateHints(Fish fish) {
    final repo = AppScope.of(context);
    final d = widget.draft;
    final history = repo.catchesOfFish(fish.id);
    final when = d.caughtAt;
    DateTime? last;
    for (final c in history) {
      if (c.caughtAt.isAfter(when)) continue;
      if (last == null || c.caughtAt.isAfter(last)) last = c.caughtAt;
    }
    final conflict = d.weightKg == null || d.extras.weightEstimated
        ? null
        : weightConflict(d.weightKg!, when, history);
    final hints = [
      ?restWarning(last, when),
      if (conflict != null)
        trf(
          'Váha {0} kg nesedí s rastom tejto ryby ({1} kg dňa {2}). '
          'Skontroluj váženie alebo či je to naozaj ona.',
          [
            dec(d.weightKg!, 1),
            dec(conflict.weightKg!, 1),
            DateFormat('d. M. yyyy', dateLocale).format(conflict.caughtAt),
          ],
        ),
    ];
    final scheme = Theme.of(context).colorScheme;
    return [
      for (final h in hints)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 20, color: scheme.tertiary),
              const SizedBox(width: 8),
              Expanded(child: Text(h)),
            ],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final result = widget.result;
    final matches = result.candidates;
    final isNew = matches.isEmpty || (result.brainSaidNew && !_showNearest);
    final (bannerIcon, bannerText) = switch (result) {
      MatchResult(:final problem?) => (Icons.warning_amber, problem),
      MatchResult(isDemo: true) => (
        Icons.science_outlined,
        tr(
          'Rozpoznávanie je zatiaľ skúšobné. Porovnaj vzor šupín na '
          'fotkách a rozhodni sám.',
        ),
      ),
      _ when result.brainSaidNew => (
        Icons.psychology_outlined,
        tr(
          'Mozog Šupiny žiadnu z týchto rýb nepotvrdil. Ak je to predsa '
          'ona, potvrď ju – mozog sa to naučí.',
        ),
      ),
      _ => (
        Icons.psychology_outlined,
        tr(
          'Mozog Šupiny porovnal vzor šupín. Skontroluj fotky a potvrď – '
          'každé potvrdenie ho zlepší.',
        ),
      ),
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(isNew ? tr('Nová ryba?') : tr('Je to niektorá z nich?')),
      ),
      body: AbsorbPointer(
        absorbing: _saving,
        child: isNew
            ? Center(
                child: SingleChildScrollView(
                  child: EmptyState(
                    icon: Icons.emoji_events,
                    title: result.isDemo
                        ? tr('Túto rybu tu ešte nikto nechytil')
                        : tr('Nová ryba?'),
                    message: !result.isDemo
                        ? (result.problem ??
                              tr(
                                'Porovnaj vzor šupín na fotkách a rozhodni sám.',
                              ))
                        : matches.isEmpty
                        ? tr(
                            'V tomto revíri sme podobnú rybu nenašli. '
                            'Si prvý, môžeš ju pomenovať!',
                          )
                        : tr(
                            'Mozog Šupiny porovnal vzor šupín s rybami '
                            'v revíri a žiadna nesedí. Si prvý, môžeš '
                            'ju pomenovať!',
                          ),
                    action: Column(
                      children: [
                        FilledButton.icon(
                          onPressed: _newFish,
                          icon: const Icon(Icons.edit),
                          label: Text(tr('Pomenovať rybu')),
                        ),
                        if (matches.isNotEmpty)
                          TextButton(
                            onPressed: () =>
                                setState(() => _showNearest = true),
                            child: Text(tr('Ukáž najbližšie ryby')),
                          ),
                      ],
                    ),
                  ),
                ),
              )
            : Column(
                children: [
                  Container(
                    margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.tertiaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Icon(bannerIcon, color: scheme.onTertiaryContainer),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            bannerText,
                            style: TextStyle(color: scheme.onTertiaryContainer),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: matches.length,
                      onPageChanged: (i) => setState(() => _page = i),
                      itemBuilder: (_, i) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: _CompareCard(
                          draft: widget.draft,
                          match: matches[i],
                          onConfirm: () => _confirm(matches[i].fish),
                        ),
                      ),
                    ),
                  ),
                  ..._candidateHints(
                    matches[_page.clamp(0, matches.length - 1)].fish,
                  ),
                  if (matches.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        trf(
                          'Kandidát {0} z {1} · '
                          'potiahni pre ďalšieho',
                          [_page + 1, matches.length],
                        ),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
      ),
      bottomNavigationBar: isNew
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: OutlinedButton.icon(
                  onPressed: _saving ? null : _newFish,
                  icon: const Icon(Icons.fiber_new),
                  label: Text(tr('Žiadna z nich – nová ryba')),
                ),
              ),
            ),
    );
  }
}

/// Porovnanie: tvoja fotka nad fotkou kandidáta (ideálne rovnaký bok).
class _CompareCard extends StatelessWidget {
  const _CompareCard({
    required this.draft,
    required this.match,
    required this.onConfirm,
  });
  final CatchDraft draft;
  final MatchCandidate match;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final theme = Theme.of(context);
    final catches = repo.catchesOfFish(match.fish.id);
    final sameSide = catches.where(
      (c) => c.side == draft.side && c.photoPath != null,
    );
    final best = catches.where((c) => c.id == match.catchId).firstOrNull;
    final ref =
        best ??
        sameSide.firstOrNull ??
        catches.where((c) => c.photoPath != null).firstOrNull;
    final pct = (match.score * 100).round();
    final manual = match.points == null && match.score == 0;
    final detail = switch (match.points) {
      final p? => '$p ${tr('bodov šupín')}',
      null when manual => tr('vyber ručne'),
      null => trf('podobnosť {0} %', [pct]),
    };

    Widget photo(String? path, String label) => Expanded(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: path == null
                ? ColoredBox(
                    color: theme.colorScheme.surfaceContainerHighest,
                    child: const Icon(Icons.image_not_supported),
                  )
                : photoImage(path),
          ),
          Positioned(
            left: 8,
            top: 8,
            child: InfoPill(label: label, onPhoto: true),
          ),
        ],
      ),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            photo(draft.photoPath, tr('Tvoj úlovok')),
            const SizedBox(height: 8),
            photo(
              ref?.photoPath,
              ref == null
                  ? match.fish.name
                  : '${match.fish.name} · ${dateFmt.format(ref.caughtAt)}',
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(match.fish.name, style: theme.textTheme.titleLarge),
                      Text(
                        trf('Chytená {0}× · {1}', [catches.length, detail]),
                        style: theme.textTheme.bodySmall,
                      ),
                      if (!manual && match.points == null) ...[
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: match.score,
                            minHeight: 6,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: onConfirm,
                  child: Text(tr('To je ona')),
                ),
              ],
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
      icon: const Icon(Icons.emoji_events, size: 40),
      title: Text(tr('Si prvý, kto ju chytil!')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr('Daj jej meno. Ostane pri nej navždy aj s tvojím menom.')),
          const SizedBox(height: 16),
          TextField(
            controller: _c,
            autofocus: true,
            maxLength: 40,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: tr('Meno ryby')),
            onSubmitted: (v) => Navigator.pop(context, v.trim()),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Zrušiť')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _c.text.trim()),
          child: Text(tr('Pomenovať')),
        ),
      ],
    );
  }
}

/// Krátke upozornenie s ikonou pod poľom formulára.
class _Hint extends StatelessWidget {
  const _Hint({required this.icon, required this.text, this.error = false});
  final IconData icon;
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: error ? scheme.error : scheme.tertiary),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
