import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../app_scope.dart';
import '../models.dart';
import '../widgets/moderation.dart';
import 'settings_screen.dart';
import '../data/stats.dart';
import '../widgets/catch_tile.dart';
import '../l10n.dart';

/// Profil rybára: fotka, meno, štatistiky a jeho úlovky.
/// Pri vlastnom profile sa dá upraviť meno a fotka a odhlásiť sa.
class AnglerScreen extends StatelessWidget {
  const AnglerScreen({super.key, required this.anglerId, this.isTab = false});
  final String anglerId;

  /// Zobrazené ako záložka „Profil“ (bez šípky späť).
  final bool isTab;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final angler = repo.anglerById(anglerId);
    final isMe = repo.currentAngler?.id == anglerId;
    final stats = anglerStats(repo, anglerId);
    final catches = repo.catchesOfAngler(anglerId);
    final theme = Theme.of(context);
    final record = stats.record;
    final recordFish = record == null ? null : repo.maybeFish(record.fishId);

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !isTab,
        title: Text(isMe ? tr('Môj profil') : angler.name),
        actions: [
          if (isMe) ...[
            IconButton(
              tooltip: tr('Upraviť profil'),
              icon: const Icon(Icons.edit),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const _EditProfileDialog(),
              ),
            ),
            IconButton(
              tooltip: tr('Nastavenia'),
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
              ),
            ),
          ] else if (repo.currentAngler != null)
            PopupMenuButton<String>(
              tooltip: tr('Ďalšie'),
              onSelected: (v) => switch (v) {
                'report' => showReportDialog(context, anglerId: anglerId),
                'block' => confirmBlock(context, angler),
                'unblock' => repo.setBlocked(anglerId, false),
                _ => null,
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'report',
                  child: ListTile(
                    leading: Icon(Icons.flag_outlined),
                    title: Text(tr('Nahlásiť rybára')),
                  ),
                ),
                if (repo.isBlocked(anglerId))
                  PopupMenuItem(
                    value: 'unblock',
                    child: ListTile(
                      leading: Icon(Icons.check_circle_outline),
                      title: Text(tr('Odblokovať')),
                    ),
                  )
                else
                  PopupMenuItem(
                    value: 'block',
                    child: ListTile(
                      leading: Icon(Icons.block),
                      title: Text(tr('Zablokovať')),
                    ),
                  ),
              ],
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: repo.refresh,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            const SizedBox(height: 16),
            Center(child: AnglerAvatar(angler: angler, radius: 44)),
            const SizedBox(height: 8),
            Center(
              child: Text(angler.name, style: theme.textTheme.headlineSmall),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  _Stat(label: tr('úlovkov'), value: '${stats.catches}'),
                  _Stat(
                    label: tr('rôznych rýb'),
                    value: '${stats.distinctFish}',
                  ),
                  _Stat(label: 'pomenoval', value: '${stats.namedFish}'),
                  _Stat(label: 'lajkov', value: '${stats.likesReceived}'),
                ],
              ),
            ),
            if (record != null && recordFish != null)
              Card(
                margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: ListTile(
                  leading: const Icon(Icons.emoji_events, color: Colors.amber),
                  title: Text(
                    trf('Osobný rekord: {0} kg', [dec(record.weightKg!, 1)]),
                  ),
                  subtitle: Text(
                    '${recordFish.name} · ${speciesLabel(recordFish.species)} · '
                    '${dateFmt.format(record.caughtAt)}',
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
              child: Text(
                isMe ? tr('Moje úlovky') : tr('Úlovky'),
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (catches.isEmpty)
              Padding(
                padding: EdgeInsets.all(16),
                child: Text(tr('Zatiaľ žiadny úlovok.')),
              ),
            for (final c in catches) CatchTile(c: c),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        children: [
          Text(value, style: t.titleLarge),
          Text(label, style: t.bodySmall, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

class _EditProfileDialog extends StatefulWidget {
  const _EditProfileDialog();

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  late final TextEditingController _name;
  String? _avatarPath;
  bool _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _name = TextEditingController(
      text: AppScope.of(context).currentAngler?.name ?? '',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final f = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 600,
      maxHeight: 600,
      imageQuality: 85,
    );
    if (f != null) setState(() => _avatarPath = f.path);
  }

  Future<void> _save() async {
    final repo = AppScope.of(context);
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr('Meno nesmie byť prázdne'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await repo.updateProfile(
        name: name == repo.currentAngler?.name ? null : name,
        avatarLocalPath: _avatarPath,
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
  Widget build(BuildContext context) {
    final me = AppScope.of(context).currentAngler!;
    return AlertDialog(
      title: Text(tr('Upraviť profil')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: _pickAvatar,
              child: _avatarPath != null
                  ? CircleAvatar(
                      radius: 40,
                      backgroundImage: imageProvider(_avatarPath!),
                    )
                  : AnglerAvatar(angler: me, radius: 40),
            ),
            TextButton.icon(
              onPressed: _pickAvatar,
              icon: const Icon(Icons.photo_library),
              label: Text(tr('Zmeniť fotku')),
            ),
            TextField(
              controller: _name,
              maxLength: 40,
              decoration: InputDecoration(labelText: tr('Meno alebo prezývka')),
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
        FilledButton(
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(tr('Uložiť')),
        ),
      ],
    );
  }
}
