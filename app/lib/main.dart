import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_scope.dart';
import 'config.dart';
import 'data/mock_repository.dart';
import 'data/repository.dart';
import 'data/supabase_repository.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('sk');
  final SupinaRepository repo;
  if (demoMode) {
    repo = MockRepository();
  } else {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabasePublishableKey,
    );
    repo = SupabaseRepository(Supabase.instance.client);
  }
  runApp(SupinaApp(repo: repo));
}

class SupinaApp extends StatelessWidget {
  const SupinaApp({super.key, required this.repo});
  final SupinaRepository repo;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      repo: repo,
      child: MaterialApp(
        title: 'Šupina',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E6B4F)),
          useMaterial3: true,
        ),
        home: Builder(
          builder: (context) => AppScope.of(context).currentAngler == null
              ? const LoginScreen()
              : const HomeScreen(),
        ),
      ),
    );
  }
}
