import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../models.dart';
import '../share/share_card.dart';
import '../theme.dart';
import '../widgets/catch_tile.dart';
import '../widgets/ui.dart';
import 'catch_screen.dart';
import '../l10n.dart';

/// Zvonček s počtom neprečítaných upozornení (do lišty obrazovky).
class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context) {
    final unread = AppScope.of(context).unreadNotifications;
    return IconButton(
      tooltip: tr('Upozornenia'),
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 9 ? '9+' : '$unread'),
        child: Icon(
          unread > 0 ? Icons.notifications : Icons.notifications_none,
        ),
      ),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const NotificationsScreen()),
      ),
    );
  }
}

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  /// Neprečítané pri otvorení: zvýraznené, kým sa obrazovka nezavrie.
  Set<String>? _fresh;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_fresh != null) return;
    final repo = AppScope.of(context);
    _fresh = {
      for (final n in repo.notifications)
        if (!n.read) n.id,
    };
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => repo.markNotificationsRead(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final items = repo.notifications;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Upozornenia'))),
      body: RefreshIndicator(
        onRefresh: repo.refresh,
        child: items.isEmpty
            ? ListView(
                children: [
                  SizedBox(height: 80),
                  EmptyState(
                    icon: Icons.notifications_none,
                    title: tr('Zatiaľ ticho'),
                    message: tr(
                      'Keď niekto chytí tvoju rybu, okomentuje alebo '
                      'označí tvoj úlovok, dozvieš sa to tu.',
                    ),
                  ),
                ],
              )
            : ListView.separated(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: items.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final n = items[i];
                  final actor = repo.anglerById(n.actorId);
                  final fish = repo.fishById(n.fishId);
                  final (icon, color, text) = switch (n.kind) {
                    NotificationKind.recatch => (
                      Icons.replay,
                      Brand.amber,
                      trf('{0} chytil {1}!', [actor.name, fish.name]),
                    ),
                    NotificationKind.comment => (
                      Icons.chat_bubble,
                      scheme.primary,
                      trf('{0} okomentoval tvoj úlovok {1}', [
                        actor.name,
                        fish.name,
                      ]),
                    ),
                    NotificationKind.like => (
                      Icons.favorite,
                      Colors.redAccent,
                      trf('{0} sa páči tvoj úlovok {1}', [
                        actor.name,
                        fish.name,
                      ]),
                    ),
                  };
                  return ListTile(
                    tileColor: _fresh!.contains(n.id)
                        ? scheme.primaryContainer.withValues(alpha: 0.18)
                        : null,
                    leading: Badge(
                      backgroundColor: color,
                      label: Icon(icon, size: 10, color: Colors.white),
                      offset: const Offset(4, 28),
                      child: AnglerAvatar(angler: actor),
                    ),
                    title: Text(text),
                    subtitle: Text(relativeTime(n.createdAt)),
                    // Moja ryba sa vrátila: pochváliť sa je najlepšia reklama.
                    trailing:
                        n.kind == NotificationKind.recatch &&
                            repo.catchById(n.catchId) != null
                        ? Builder(
                            builder: (ctx) => IconButton(
                              tooltip: trf('Zdieľať: {0} sa vrátila', [
                                fish.name,
                              ]),
                              icon: const Icon(Icons.ios_share),
                              onPressed: () => shareCatch(
                                ctx,
                                repo.catchById(n.catchId)!,
                                returned: true,
                              ),
                            ),
                          )
                        : null,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CatchScreen(catchId: n.catchId),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
