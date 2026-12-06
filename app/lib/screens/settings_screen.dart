import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/photo_upload.dart';
import '../legal.dart';
import '../share/share_card.dart';
import '../widgets/catch_tile.dart';
import '../widgets/ui.dart';
import '../l10n.dart';

/// Nastavenia: zablokovaní rybári, zásady, odhlásenie, zmazanie účtu.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _deleteAccount(BuildContext context) async {
    final repo = AppScope.of(context);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteAccountDialog(),
    );
    if (ok != true) return;
    try {
      await repo.deleteAccount();
      nav.popUntil((r) => r.isFirst);
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Účet a tvoje údaje sú zmazané.'))),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(trf('Účet sa nepodarilo zmazať: {0}', [e]))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final blocked = repo.blockedAnglers;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Nastavenia'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          ListTile(
            leading: const Icon(Icons.group_add),
            title: Text(tr('Pozvať parťáka')),
            onTap: () => shareInvite(context),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader(tr('Zablokovaní rybári')),
          ),
          if (blocked.isEmpty)
            ListTile(
              leading: Icon(Icons.block),
              title: Text(tr('Nikoho nemáš zablokovaného')),
            )
          else
            for (final a in blocked)
              ListTile(
                leading: AnglerAvatar(angler: a),
                title: Text(a.name),
                trailing: TextButton(
                  onPressed: () => repo.setBlocked(a.id, false),
                  child: Text(tr('Odblokovať')),
                ),
              ),
          ListTile(
            leading: const Icon(Icons.translate),
            title: Text(tr('Jazyk')),
            subtitle: Text(appLang.label),
            onTap: () => _chooseLang(context),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader(tr('Súkromie a pravidlá')),
          ),
          const _BlurTile(),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: Text(tr('Zásady ochrany súkromia')),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const LegalScreen(privacy: true),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.gavel_outlined),
            title: Text(tr('Podmienky používania')),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const LegalScreen(privacy: false),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader(tr('Účet')),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: Text(tr('Odhlásiť sa')),
            onTap: () async {
              final nav = Navigator.of(context);
              if (repo.pending.isNotEmpty) {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(tr('Máš neodoslané úlovky')),
                    content: Text(
                      trf(
                        'V telefóne čaká {0} úlovkov bez '
                        'signálu. Po odhlásení sa zahodia.',
                        [repo.pending.length],
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(tr('Zostať')),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(tr('Odhlásiť a zahodiť')),
                      ),
                    ],
                  ),
                );
                if (ok != true) return;
              }
              nav.popUntil((r) => r.isFirst);
              await repo.signOut();
            },
          ),
          ListTile(
            leading: Icon(
              Icons.delete_forever,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(
              tr('Zmazať účet'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            subtitle: Text(tr('Natrvalo zmaže tvoje úlovky, fotky a profil')),
            onTap: () => _deleteAccount(context),
          ),
        ],
      ),
    );
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _ctrl.text.trim().toUpperCase() == tr('ZMAZAŤ');
    return AlertDialog(
      title: Text(tr('Zmazať účet natrvalo?')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'Zmažú sa všetky tvoje úlovky, fotky, komentáre, lajky a profil. '
              'Ryby, ktoré si pomenoval a chytili ich aj iní, zostanú s menom. '
              'Toto sa nedá vrátiť.',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: tr('Na potvrdenie napíš ZMAZAŤ'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('Zrušiť')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: ok ? () => Navigator.pop(context, true) : null,
          child: Text(tr('Zmazať účet')),
        ),
      ],
    );
  }
}

/// Zásady ochrany súkromia alebo podmienky používania.
class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key, required this.privacy});
  final bool privacy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sections = privacy ? privacySections : termsSections;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          privacy ? tr('Zásady ochrany súkromia') : tr('Podmienky používania'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Text(
            trf('Platné od {0}', [legalVersion]),
            style: theme.textTheme.bodySmall,
          ),
          for (final (title, body) in sections) ...[
            const SizedBox(height: 20),
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(body, style: theme.textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }
}

Future<void> _chooseLang(BuildContext context) async {
  final current = await savedAppLang();
  if (!context.mounted) return;
  // null = podľa telefónu; '' = zrušené
  final picked = await showDialog<Object>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(tr('Jazyk')),
      children: [
        RadioGroup<Object>(
          groupValue: current ?? 'system',
          onChanged: (v) => Navigator.pop(ctx, v),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RadioListTile<Object>(
                value: 'system',
                title: Text(tr('Podľa telefónu')),
              ),
              for (final l in AppLang.values)
                RadioListTile<Object>(value: l, title: Text(l.label)),
            ],
          ),
        ),
      ],
    ),
  );
  if (picked == null) return;
  await saveAppLang(picked is AppLang ? picked : null);
}

/// Predvolené rozmazanie pozadia fotiek (skrytie revíru).
class _BlurTile extends StatefulWidget {
  const _BlurTile();

  @override
  State<_BlurTile> createState() => _BlurTileState();
}

class _BlurTileState extends State<_BlurTile> {
  bool? _on;

  @override
  void initState() {
    super.initState();
    blurBackgroundDefault().then((v) {
      if (mounted) setState(() => _on = v);
    });
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    secondary: const Icon(Icons.blur_on),
    title: Text(tr('Rozmazať pozadie fotiek')),
    subtitle: Text(
      tr('Okolie ryby sa pred zverejnením rozmaže, aby nebolo poznať revír.'),
    ),
    value: _on ?? true,
    onChanged: _on == null
        ? null
        : (v) {
            setState(() => _on = v);
            setBlurBackgroundDefault(v);
          },
  );
}
