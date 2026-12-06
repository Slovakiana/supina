import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_scope.dart';
import 'config.dart';
import 'l10n.dart';
import 'data/mock_repository.dart';
import 'data/offline_queue.dart';
import 'data/weather.dart';
import 'data/repository.dart';
import 'data/supabase_repository.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/onboarding_screen.dart';
import 'theme.dart';

const _onboardingKey = 'onboarding_done_v1';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('sk');
  await initializeDateFormatting('cs');
  final prefs = await SharedPreferences.getInstance();
  await loadAppLang(prefs);
  final SupinaRepository repo;
  if (demoMode) {
    repo = MockRepository();
  } else {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabasePublishableKey,
    );
    final client = Supabase.instance.client;
    // Fronta sa načíta po prihlásení (každý rybár má vlastnú).
    repo = SupabaseRepository(client)
      ..pendingStore = FilePendingStore(() => client.auth.currentUser?.id)
      ..weatherAt = const WeatherService().at;
  }
  runApp(
    SupinaApp(
      repo: repo,
      showOnboarding: !(prefs.getBool(_onboardingKey) ?? false),
      onOnboardingDone: () => prefs.setBool(_onboardingKey, true),
    ),
  );
}

class SupinaApp extends StatefulWidget {
  const SupinaApp({
    super.key,
    required this.repo,
    this.showOnboarding = false,
    this.onOnboardingDone,
  });
  final SupinaRepository repo;
  final bool showOnboarding;
  final VoidCallback? onOnboardingDone;

  @override
  State<SupinaApp> createState() => _SupinaAppState();
}

class _SupinaAppState extends State<SupinaApp> {
  late bool _onboarding = widget.showOnboarding;

  /// Po návrate do appky skús odoslať čakajúce úlovky.
  late final _lifecycle = AppLifecycleListener(
    onResume: () {
      final repo = widget.repo;
      if (repo.currentAngler == null) return;
      // Nové upozornenia a úlovky; refresh odošle aj čakajúce úlovky.
      repo.refresh().catchError((Object e) => debugPrint('refresh: $e'));
    },
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppLang>(
      valueListenable: appLangChanged,
      builder: (context, lang, _) => AppScope(
        repo: widget.repo,
        child: MaterialApp(
          // Nový kľúč = celá appka sa prekreslí v novom jazyku.
          key: ValueKey(lang),
          title: 'Šupina',
          locale: lang.locale,
          supportedLocales: [for (final l in AppLang.values) l.locale],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: ThemeMode.system,
          home: Builder(
            builder: (context) {
              if (_onboarding) {
                return OnboardingScreen(
                  onDone: () {
                    widget.onOnboardingDone?.call();
                    setState(() => _onboarding = false);
                  },
                );
              }
              return AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: AppScope.of(context).currentAngler == null
                    ? const LoginScreen()
                    : const HomeScreen(),
              );
            },
          ),
        ),
      ),
    );
  }
}
