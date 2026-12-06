import 'dart:convert';
import 'dart:io';

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app_scope.dart';
import '../data/repository.dart';
import '../l10n.dart';
import '../models.dart';

String _cell(String v) =>
    v.contains(RegExp(r'[;"\n]')) ? '"${v.replaceAll('"', '""')}"' : v;

String _num(double? v, int digits) =>
    v == null ? '' : v.toStringAsFixed(digits).replaceAll('.', ',');

/// Sumár úlovkov rybára za rok ako CSV (oddeľovač „;“, desatinná čiarka –
/// otvorí sa v Exceli). Podklad na prepis do papierového sumára SRZ/ČRS.
String seasonCsv(SupinaRepository repo, String anglerId, int year) {
  final rows = [
    for (final c in repo.catchesOfAngler(anglerId))
      if (c.caughtAt.year == year) c,
  ]..sort((a, b) => a.caughtAt.compareTo(b.caughtAt));
  final date = DateFormat('d.M.yyyy');
  final time = DateFormat('H:mm');
  final out = StringBuffer()
    ..writeln(
      [
        tr('Dátum'),
        tr('Čas'),
        tr('Číslo revíru'),
        tr('Revír'),
        tr('Druh'),
        tr('Ryba'),
        tr('Váha (kg)'),
        tr('Dĺžka (cm)'),
        tr('Ponechaná'),
      ].map(_cell).join(';'),
    );
  for (final c in rows) {
    final fish = repo.maybeFish(c.fishId);
    final water = fish == null ? null : repo.maybeWater(fish.waterId);
    out.writeln(
      [
        date.format(c.caughtAt),
        time.format(c.caughtAt),
        water?.code ?? '',
        water?.name ?? '',
        fish == null ? '' : speciesLabel(fish.species),
        fish?.name ?? '',
        c.extras.weightEstimated ? '' : _num(c.weightKg, 2),
        _num(c.lengthCm, 0),
        switch (c.extras.released) {
          true => tr('nie'),
          false => tr('áno'),
          null => '',
        },
      ].map(_cell).join(';'),
    );
  }
  return out.toString();
}

/// Zdieľa sumár za rok ako súbor CSV.
Future<void> shareSeasonCsv(BuildContext context, int year) async {
  final repo = AppScope.of(context);
  final me = repo.currentAngler;
  if (me == null) return;
  final box = context.findRenderObject() as RenderBox?;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/supina-sumar-$year.csv');
    // BOM, aby Excel spoznal UTF-8 (diakritika).
    await file.writeAsBytes([
      0xEF,
      0xBB,
      0xBF,
      ...utf8.encode(seasonCsv(repo, me.id, year)),
    ]);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/csv')],
        subject: trf('Sumár úlovkov {0}', [year]),
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(trf('Export sa nepodaril: {0}', [e]))),
    );
  }
}
