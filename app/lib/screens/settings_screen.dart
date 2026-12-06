import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../legal.dart';
import '../share/share_card.dart';
import '../widgets/catch_tile.dart';
import '../widgets/ui.dart';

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
        const SnackBar(content: Text('Účet a tvoje údaje sú zmazané.')),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Účet sa nepodarilo zmazať: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final blocked = repo.blockedAnglers;
    return Scaffold(
      appBar: AppBar(title: const Text('Nastavenia')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          ListTile(
            leading: const Icon(Icons.group_add),
            title: const Text('Pozvať parťáka'),
            onTap: () => shareInvite(context),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader('Zablokovaní rybári'),
          ),
          if (blocked.isEmpty)
            const ListTile(
              leading: Icon(Icons.block),
              title: Text('Nikoho nemáš zablokovaného'),
            )
          else
            for (final a in blocked)
              ListTile(
                leading: AnglerAvatar(angler: a),
                title: Text(a.name),
                trailing: TextButton(
                  onPressed: () => repo.setBlocked(a.id, false),
                  child: const Text('Odblokovať'),
                ),
              ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader('Súkromie a pravidlá'),
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Zásady ochrany súkromia'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const LegalScreen(privacy: true),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.gavel_outlined),
            title: const Text('Podmienky používania'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const LegalScreen(privacy: false),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader('Účet'),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Odhlásiť sa'),
            onTap: () async {
              final nav = Navigator.of(context);
              if (repo.pending.isNotEmpty) {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Máš neodoslané úlovky'),
                    content: Text(
                      'V telefóne čaká ${repo.pending.length} úlovkov bez '
                      'signálu. Po odhlásení sa zahodia.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Zostať'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Odhlásiť a zahodiť'),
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
              'Zmazať účet',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            subtitle: const Text('Natrvalo zmaže tvoje úlovky, fotky a profil'),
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
    final ok = _ctrl.text.trim().toUpperCase() == 'ZMAZAŤ';
    return AlertDialog(
      title: const Text('Zmazať účet natrvalo?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Zmažú sa všetky tvoje úlovky, fotky, komentáre, lajky a profil. '
            'Ryby, ktoré si pomenoval a chytili ich aj iní, zostanú s menom. '
            'Toto sa nedá vrátiť.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Na potvrdenie napíš ZMAZAŤ',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Zrušiť'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: ok ? () => Navigator.pop(context, true) : null,
          child: const Text('Zmazať účet'),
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
          privacy ? 'Zásady ochrany súkromia' : 'Podmienky používania',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Text('Platné od $legalVersion', style: theme.textTheme.bodySmall),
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
