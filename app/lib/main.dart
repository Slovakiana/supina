import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app_scope.dart';
import 'data/repository.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('sk');
  runApp(SupinaApp(repo: MockRepository()));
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
