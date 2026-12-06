import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../models.dart';
import '../l10n.dart';

List<String> get _reasons => [
  tr('Nevhodná alebo urážlivá fotka'),
  tr('Urážanie, obťažovanie'),
  tr('Spam alebo reklama'),
  tr('Nie je to ryba / falošný úlovok'),
  tr('Iné'),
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
      SnackBar(
        content: Text(tr('Ďakujeme, nahlásenie skontrolujeme do 24 hodín.')),
      ),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(trf('Nahlásenie sa nepodarilo odoslať: {0}', [e])),
      ),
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
    title: Text(tr('Nahlásiť')),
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
              decoration: InputDecoration(
                labelText: tr('Podrobnosti (voliteľné)'),
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Zrušiť')),
      ),
      FilledButton(
        onPressed: _reason == null
            ? null
            : () {
                final d = _detail.text.trim();
                Navigator.pop(context, d.isEmpty ? _reason : '$_reason: $d');
              },
        child: Text(tr('Nahlásiť')),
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
      title: Text(trf('Zablokovať {0}?', [angler.name])),
      content: Text(
        tr(
          'Jeho úlovky a komentáre sa ti prestanú zobrazovať. Odblokovať ho '
          'môžeš v profile v časti Zablokovaní rybári.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(tr('Zrušiť')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr('Zablokovať')),
        ),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await repo.setBlocked(angler.id, true);
    messenger.showSnackBar(
      SnackBar(content: Text(trf('{0} je zablokovaný.', [angler.name]))),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(trf('Nepodarilo sa: {0}', [e]))),
    );
  }
}
