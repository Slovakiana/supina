import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../widgets/catch_tile.dart';

class FeedScreen extends StatelessWidget {
  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final feed = AppScope.of(context).feed;
    return Scaffold(
      appBar: AppBar(title: const Text('Najnovšie úlovky')),
      body: feed.isEmpty
          ? const Center(child: Text('Zatiaľ žiadne úlovky.'))
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: feed.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) => CatchTile(c: feed[i]),
            ),
    );
  }
}
