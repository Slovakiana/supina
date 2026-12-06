import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../app_scope.dart';
import '../models.dart';
import '../screens/catch_screen.dart';
import '../l10n.dart';

DateFormat get dateFmt => DateFormat('d. M. yyyy', dateLocale);

String measures(Catch c) => [
  ?c.weightLabel,
  if (c.lengthCm != null) '${dec(c.lengthCm!, 0)} cm',
].join(' · ');

/// Obrázok zo siete (URL) alebo zo súboru v telefóne.
/// Fotka úlovku. [cacheWidth] = šírka v pixeloch, na ktorú sa fotka
/// dekóduje: náhľad nemusí držať v pamäti celú 2400 px fotku.
Widget photoImage(
  String path, {
  BoxFit fit = BoxFit.cover,
  int? cacheWidth,
  String? semanticLabel,
}) => path.startsWith('http')
    ? Image.network(
        path,
        fit: fit,
        cacheWidth: cacheWidth,
        semanticLabel: semanticLabel,
        errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
        loadingBuilder: (_, child, progress) => progress == null
            ? child
            : const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      )
    : Image.file(
        File(path),
        fit: fit,
        cacheWidth: cacheWidth,
        semanticLabel: semanticLabel,
      );

/// Šírka v pixeloch pre náhľad danej logickej šírky.
int thumbWidth(BuildContext context, double logical) =>
    (logical * MediaQuery.devicePixelRatioOf(context)).round();

ImageProvider imageProvider(String path) => path.startsWith('http')
    ? NetworkImage(path)
    : FileImage(File(path)) as ImageProvider;

class CatchPhoto extends StatelessWidget {
  const CatchPhoto({super.key, required this.path, this.size = 56});
  final String? path;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = path;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox.square(
        dimension: size,
        child: p != null
            ? photoImage(p, cacheWidth: thumbWidth(context, size))
            : ColoredBox(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: const Icon(Icons.set_meal),
              ),
      ),
    );
  }
}

/// Kruhová profilová fotka rybára (alebo jeho iniciála).
class AnglerAvatar extends StatelessWidget {
  const AnglerAvatar({super.key, required this.angler, this.radius = 20});
  final Angler angler;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = angler.avatarUrl;
    return CircleAvatar(
      radius: radius,
      backgroundImage: url != null
          ? ResizeImage(
              imageProvider(url),
              width: thumbWidth(context, radius * 2),
              policy: ResizeImagePolicy.fit,
            )
          : null,
      child: url == null
          ? Text(
              angler.name.isEmpty ? '?' : angler.name[0].toUpperCase(),
              style: TextStyle(fontSize: radius * 0.8),
            )
          : null,
    );
  }
}

/// Riadok úlovku vo feede, v histórii ryby a v profile.
class CatchTile extends StatelessWidget {
  const CatchTile({super.key, required this.c, this.showFish = true});
  final Catch c;
  final bool showFish;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final fish = repo.maybeFish(c.fishId);
    if (fish == null) return const SizedBox.shrink();
    final angler = repo.anglerById(c.anglerId);
    final water = repo.waterById(fish.waterId);
    final likes = repo.likeCount(c.id);
    final comments = repo.commentCount(c.id);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return ListTile(
      leading: CatchPhoto(path: c.photoPath),
      title: Text(
        showFish ? '${fish.name} · ${speciesLabel(fish.species)}' : angler.name,
      ),
      subtitle: Text(
        [
          if (showFish) angler.name,
          water.name,
          dateFmt.format(c.caughtAt),
          measures(c),
        ].where((s) => s.isNotEmpty).join(' · '),
      ),
      trailing: (likes > 0 || comments > 0)
          ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (likes > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.favorite, size: 14, color: muted),
                      Text(' $likes', style: TextStyle(color: muted)),
                    ],
                  ),
                if (comments > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.chat_bubble, size: 14, color: muted),
                      Text(' $comments', style: TextStyle(color: muted)),
                    ],
                  ),
              ],
            )
          : null,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => CatchScreen(catchId: c.id)),
      ),
    );
  }
}
