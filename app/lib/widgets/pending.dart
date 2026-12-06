import 'dart:io';

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/offline_queue.dart';
import '../l10n.dart';
import '../models.dart' show speciesLabel;

/// Pruh nad zoznamom: bez signálu a/alebo úlovky čakajúce na odoslanie.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final pending = repo.pending;
    final failed = pending.where((p) => p.error != null).length;
    if (!repo.offline && pending.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final waiting = pending.length - failed;
    final parts = [
      if (repo.offline) tr('Si bez signálu, ukazujem uložené dáta.'),
      if (waiting > 0) trf('{0} čaká na odoslanie.', [_count(waiting)]),
      if (failed > 0) trf('{0} sa nepodarilo odoslať.', [_count(failed)]),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Material(
        color: failed > 0 ? scheme.errorContainer : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: pending.isEmpty ? null : () => showPendingSheet(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(
                  repo.offline ? Icons.cloud_off : Icons.cloud_upload_outlined,
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(parts.join(' '))),
                if (pending.isNotEmpty) const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _count(int n) => switch (n) {
    1 => tr('1 úlovok'),
    < 5 => trf('{0} úlovky', [n]),
    _ => trf('{0} úlovkov', [n]),
  };
}

Future<void> showPendingSheet(BuildContext context) => showModalBottomSheet(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => const _PendingSheet(),
);

class _PendingSheet extends StatefulWidget {
  const _PendingSheet();

  @override
  State<_PendingSheet> createState() => _PendingSheetState();
}

class _PendingSheetState extends State<_PendingSheet> {
  bool _sending = false;

  Future<void> _send() async {
    final repo = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    final sent = await repo.syncPending(retryFailed: true);
    if (!mounted) return;
    setState(() => _sending = false);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          sent > 0
              ? trf('Odoslané: {0}', [sent])
              : repo.pending.any((p) => p.error == null)
              ? tr('Stále nie je signál. Skúsim to znova sám.')
              : tr('Nepodarilo sa odoslať.'),
        ),
      ),
    );
    if (repo.pending.isEmpty) Navigator.pop(context);
  }

  Future<void> _discard(PendingCatch p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Zahodiť úlovok?')),
        content: Text(tr('Úlovok sa neodošle a fotka sa zmaže z appky.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Nechať')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Zahodiť')),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await AppScope.of(context).discardPending(p.id);
      if (mounted && AppScope.of(context).pending.isEmpty) {
        Navigator.pop(context);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final theme = Theme.of(context);
    final fmt = DateFormat('d. M. H:mm', dateLocale);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              tr('Čakajúce úlovky'),
              style: theme.textTheme.titleLarge,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              tr('Sú uložené v telefóne. Keď bude signál, odošlem ich samé.'),
              style: theme.textTheme.bodySmall,
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final p in repo.pending)
                  ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox.square(
                        dimension: 48,
                        child: File(p.photoPath).existsSync()
                            ? Image.file(File(p.photoPath), fit: BoxFit.cover)
                            : const Icon(Icons.image_not_supported),
                      ),
                    ),
                    title: Text(
                      p.isNewFish
                          ? trf('Nová ryba {0}', [p.newFishName])
                          : repo.maybeFish(p.fishId!)?.name ?? tr('Úlovok'),
                    ),
                    subtitle: Text(
                      p.error == null
                          ? '${speciesLabel(p.species)} · ${fmt.format(p.caughtAt)}'
                          : 'Chyba: ${p.error}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: p.error == null
                          ? null
                          : TextStyle(color: theme.colorScheme.error),
                    ),
                    trailing: IconButton(
                      tooltip: tr('Zahodiť'),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _discard(p),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.icon(
              onPressed: _sending ? null : _send,
              icon: _sending
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_upload),
              label: Text(tr('Odoslať teraz')),
            ),
          ),
        ],
      ),
    );
  }
}
