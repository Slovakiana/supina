import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/stats.dart';
import '../models.dart';
import '../screens/angler_screen.dart';
import '../screens/catch_screen.dart';
import '../screens/fish_screen.dart';
import '../theme.dart';
import 'catch_tile.dart';
import 'ui.dart';
import '../l10n.dart';

/// Karta úlovku vo feede: rybár, veľká fotka (dvojklik = páči sa mi),
/// miery na fotke, ryba a akcie.
class FeedCard extends StatefulWidget {
  const FeedCard({super.key, required this.c});
  final Catch c;

  @override
  State<FeedCard> createState() => _FeedCardState();
}

class _FeedCardState extends State<FeedCard>
    with SingleTickerProviderStateMixin {
  late final _heart = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void dispose() {
    _heart.dispose();
    super.dispose();
  }

  Future<void> _like({bool fromDoubleTap = false}) async {
    final repo = AppScope.of(context);
    if (fromDoubleTap) {
      _heart.forward(from: 0);
      if (repo.isLikedByMe(widget.c.id)) return; // dvojklik len pridáva
    }
    HapticFeedback.lightImpact();
    try {
      await repo.toggleLike(widget.c.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(trf('Nepodarilo sa: {0}', [e]))));
      }
    }
  }

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final c = widget.c;
    final fish = repo.maybeFish(c.fishId);
    if (fish == null) return const SizedBox.shrink();
    final angler = repo.anglerById(c.anglerId);
    final water = repo.waterById(fish.waterId);
    final fishCatches = repo.catchesOfFish(fish.id);
    final isFirst = fishCatches.isNotEmpty && fishCatches.last.id == c.id;
    final liked = repo.isLikedByMe(c.id);
    final likes = repo.likeCount(c.id);
    final comments = repo.commentCount(c.id);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Hlavička: rybár, revír, čas
          InkWell(
            onTap: () => _push(AnglerScreen(anglerId: angler.id)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
              child: Row(
                children: [
                  AnglerAvatar(angler: angler, radius: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(angler.name, style: theme.textTheme.titleSmall),
                        Text(
                          '${water.name} · ${relativeTime(c.caughtAt)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Fotka
          GestureDetector(
            onTap: () => _push(CatchScreen(catchId: c.id)),
            onDoubleTap: () => _like(fromDoubleTap: true),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (c.photoPath != null)
                    Hero(
                      tag: 'photo-${c.id}',
                      child: photoImage(
                        c.photoPath!,
                        semanticLabel: trf('Fotka úlovku: {0}', [fish.name]),
                        cacheWidth: thumbWidth(
                          context,
                          MediaQuery.sizeOf(context).width,
                        ),
                      ),
                    )
                  else
                    ColoredBox(
                      color: scheme.primaryContainer,
                      child: Icon(
                        Icons.set_meal,
                        size: 64,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  Positioned(
                    left: 12,
                    bottom: 12,
                    right: 12,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (c.weightKg != null)
                          InfoPill(
                            label: c.weightLabel!,
                            icon: Icons.scale,
                            onPhoto: true,
                          ),
                        if (c.lengthCm != null)
                          InfoPill(
                            label: '${dec(c.lengthCm!, 0)} cm',
                            icon: Icons.straighten,
                            onPhoto: true,
                          ),
                        if (repo.verified(c))
                          InfoPill(
                            label: tr('Overená'),
                            icon: Icons.verified,
                            onPhoto: true,
                          ),
                      ],
                    ),
                  ),
                  if (isFirst)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Brand.amber,
                          borderRadius: BorderRadius.circular(100),
                        ),
                        child: Text(
                          tr('Nová ryba!'),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: Colors.black,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  // Srdce po dvojkliku
                  Center(
                    child: ScaleTransition(
                      scale: TweenSequence([
                        TweenSequenceItem(
                          tween: Tween(begin: 0.0, end: 1.2),
                          weight: 30,
                        ),
                        TweenSequenceItem(
                          tween: Tween(begin: 1.2, end: 1.0),
                          weight: 20,
                        ),
                        TweenSequenceItem(
                          tween: ConstantTween(1.0),
                          weight: 30,
                        ),
                        TweenSequenceItem(
                          tween: Tween(begin: 1.0, end: 0.0),
                          weight: 20,
                        ),
                      ]).animate(_heart),
                      child: const Icon(
                        Icons.favorite,
                        size: 96,
                        color: Colors.white,
                        shadows: [Shadow(blurRadius: 24)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Ryba
          InkWell(
            onTap: () => _push(FishScreen(fishId: fish.id)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(fish.name, style: theme.textTheme.titleLarge),
                        Text(
                          isFirst
                              ? trf('{0} · pomenoval {1}', [
                                  speciesLabel(fish.species),
                                  angler.name,
                                ])
                              : trf(
                                  '{0} · chytená '
                                  '{1}×',
                                  [
                                    speciesLabel(fish.species),
                                    fishCatches.length,
                                  ],
                                ),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
          // Akcie
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 8, 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: liked ? tr('Už sa mi nepáči') : tr('Páči sa mi'),
                  onPressed: _like,
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (child, a) =>
                        ScaleTransition(scale: a, child: child),
                    child: Icon(
                      liked ? Icons.favorite : Icons.favorite_border,
                      key: ValueKey(liked),
                      color: liked ? Brand.coral : null,
                    ),
                  ),
                ),
                Text('$likes'),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: tr('Komentáre'),
                  onPressed: () => _push(CatchScreen(catchId: c.id)),
                  icon: const Icon(Icons.chat_bubble_outline),
                ),
                Text('$comments'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
