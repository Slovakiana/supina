import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../widgets/feed_card.dart';
import '../widgets/pending.dart';
import '../widgets/ui.dart';
import 'add_catch_screen.dart';
import 'notifications_screen.dart';
import '../l10n.dart';

/// Domovská záložka: najnovšie úlovky s filtrom podľa revíru.
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  String? _waterId;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final feed = [
      for (final c in repo.feed)
        if (_waterId == null || repo.maybeFish(c.fishId)?.waterId == _waterId)
          c,
    ];
    final waters = repo.waters;
    final theme = Theme.of(context);

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: repo.refresh,
        edgeOffset: 120,
        child: CustomScrollView(
          slivers: [
            SliverAppBar.large(
              title: Row(
                children: [
                  Icon(Icons.set_meal, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  const Text('Šupina'),
                ],
              ),
              actions: const [NotificationBell()],
            ),
            const SliverToBoxAdapter(child: OfflineBanner()),
            if (waters.length > 1)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(tr('Všetky revíry')),
                          selected: _waterId == null,
                          onSelected: (_) => setState(() => _waterId = null),
                        ),
                      ),
                      for (final w in waters)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(w.name),
                            selected: _waterId == w.id,
                            onSelected: (_) => setState(() => _waterId = w.id),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (feed.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: EmptyState(
                    icon: Icons.photo_camera,
                    title: tr('Zatiaľ žiadne úlovky'),
                    message: tr(
                      'Odfoť svoju prvú rybu. Ak ju ešte nikto nechytil, '
                      'môžeš ju pomenovať.',
                    ),
                    action: FilledButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const AddCatchScreen(),
                        ),
                      ),
                      icon: const Icon(Icons.add_a_photo),
                      label: Text(tr('Pridať úlovok')),
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 112),
                sliver: SliverList.separated(
                  itemCount: feed.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (_, i) =>
                      FeedCard(key: ValueKey(feed[i].id), c: feed[i]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
