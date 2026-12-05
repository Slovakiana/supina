import 'package:flutter/material.dart';

import 'add_catch_screen.dart';
import 'feed_screen.dart';
import 'profile_screen.dart';
import 'waters_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  static const _pages = [FeedScreen(), WatersScreen(), ProfileScreen()];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _pages[_tab],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const AddCatchScreen())),
        icon: const Icon(Icons.photo_camera),
        label: const Text('Úlovok'),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dynamic_feed),
            label: 'Úlovky',
          ),
          NavigationDestination(icon: Icon(Icons.water), label: 'Revíry'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Profil'),
        ],
      ),
    );
  }
}
