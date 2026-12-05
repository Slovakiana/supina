import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../widgets/catch_tile.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final me = repo.currentAngler!;
    final catches = repo.catchesOfAngler(me.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(me.name),
        actions: [
          IconButton(
            tooltip: 'Odhlásiť',
            icon: const Icon(Icons.logout),
            onPressed: repo.signOut,
          ),
        ],
      ),
      body: catches.isEmpty
          ? const Center(child: Text('Zatiaľ nemáš žiadny úlovok.'))
          : ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Moje úlovky (${catches.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                for (final c in catches) CatchTile(c: c),
              ],
            ),
    );
  }
}
