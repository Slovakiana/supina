import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import 'angler_screen.dart';

/// Záložka „Profil“ – profil prihláseného rybára.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final me = AppScope.of(context).currentAngler;
    if (me == null) return const SizedBox.shrink();
    return AnglerScreen(anglerId: me.id, isTab: true);
  }
}
