import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import 'add_catch_screen.dart';
import 'feed_screen.dart';
import 'profile_screen.dart';
import 'season_screen.dart';
import 'waters_screen.dart';
import '../l10n.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int? _tab;

  /// Nový rybár bez úlovkov od iných začne na Mojej sezóne, nie na
  /// prázdnom feede.
  int _initialTab() {
    final repo = AppScope.of(context);
    final me = repo.currentAngler?.id;
    return repo.feed.any((c) => c.anglerId != me) ? 0 : 1;
  }

  @override
  Widget build(BuildContext context) {
    final tab = _tab ??= _initialTab();
    return Scaffold(
      // IndexedStack drží pozíciu posúvania každej záložky.
      body: IndexedStack(
        index: tab,
        children: const [
          FeedScreen(),
          SeasonScreen(),
          WatersScreen(),
          ProfileScreen(),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const AddCatchScreen(startCamera: true),
          ),
        ),
        icon: const Icon(Icons.add_a_photo),
        label: Text(tr('Úlovok')),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: tr('Úlovky'),
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: tr('Sezóna'),
          ),
          NavigationDestination(
            icon: Icon(Icons.water_outlined),
            selectedIcon: Icon(Icons.water),
            label: tr('Revíry'),
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: tr('Profil'),
          ),
        ],
      ),
    );
  }
}
