import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../models.dart';

const _reasons = [
  'Nevhodná alebo urážlivá fotka',
  'Urážanie, obťažovanie',
  'Spam alebo reklama',
  'Nie je to ryba / falošný úlovok',
  'Iné',
];

/// Nahlásenie úlovku, komentára alebo rybára (pravidlá obchodov).
Future<void> showReportDialog(
  BuildContext context, {
  String? catchId,
  String? commentId,
  String? anglerId,
}) async {
  final repo = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final reason = await showDialog<String>(
    context: context,
    builder: (_) => const _ReportDialog(),
  );
  if (reason == null) return;
  try {
    await repo.report(
      catchId: catchId,
      commentId: commentId,
      anglerId: anglerId,
      reason: reason,
    );
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Ďakujeme, nahlásenie skontrolujeme do 24 hodín.'),
      ),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Nahlásenie sa nepodarilo odoslať: $e')),
    );
  }
}

class _ReportDialog extends StatefulWidget {
  const _ReportDialog();

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  String? _reason;
  final _detail = TextEditingController();

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nahlásiť'),
    content: SingleChildScrollView(
      child: RadioGroup<String>(
        groupValue: _reason,
        onChanged: (v) => setState(() => _reason = v),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final r in _reasons)
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                value: r,
                title: Text(r),
              ),
            TextField(
              controller: _detail,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'Podrobnosti (voliteľné)',
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Zrušiť'),
      ),
      FilledButton(
        onPressed: _reason == null
            ? null
            : () {
                final d = _detail.text.trim();
                Navigator.pop(context, d.isEmpty ? _reason : '$_reason: $d');
              },
        child: const Text('Nahlásiť'),
      ),
    ],
  );
}

/// Zablokovanie rybára s potvrdením.
Future<void> confirmBlock(BuildContext context, Angler angler) async {
  final repo = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Zablokovať ${angler.name}?'),
      content: const Text(
        'Jeho úlovky a komentáre sa ti prestanú zobrazovať. Odblokovať ho '
        'môžeš v profile v časti Zablokovaní rybári.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Zrušiť'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Zablokovať'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await repo.setBlocked(angler.id, true);
    messenger.showSnackBar(
      SnackBar(content: Text('${angler.name} je zablokovaný.')),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Nepodarilo sa: $e')));
  }
}
