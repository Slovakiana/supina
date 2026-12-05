import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../widgets/catch_tile.dart';

class FeedScreen extends StatelessWidget {
  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final feed = repo.feed;
    return Scaffold(
      appBar: AppBar(title: const Text('Najnovšie úlovky')),
      body: RefreshIndicator(
        onRefresh: repo.refresh,
        child: feed.isEmpty
            ? ListView(
                children: const [
                  SizedBox(height: 160),
                  Center(
                    child: Text(
                      'Zatiaľ žiadne úlovky.\n'
                      'Pridaj prvý tlačidlom „Úlovok“.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              )
            : ListView.separated(
                padding: const EdgeInsets.only(bottom: 96),
                itemCount: feed.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) => CatchTile(c: feed[i]),
              ),
      ),
    );
  }
}
