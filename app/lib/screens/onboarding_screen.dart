import 'package:material_ui/material_ui.dart';

import '../l10n.dart';

/// Úvodné obrazovky pri prvom spustení.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _Page {
  const _Page(this.icon, this.title, this.text);
  final IconData icon;
  final String title;
  final String text;
}

List<_Page> get _pages => [
  _Page(
    Icons.set_meal,
    tr('Každá ryba má svoj odtlačok'),
    tr(
      'Vzor šupín je jedinečný ako odtlačok prsta. Šupina podľa neho spozná, '
      'či tvoj úlovok už niekto chytil.',
    ),
  ),
  _Page(
    Icons.photo_camera,
    tr('Odfoť celý bok ryby'),
    tr(
      'Zarovnaj rybu do obrysu vo foťáku, foť kolmo zboku a bez prstov '
      'cez šupiny. Čím lepšia fotka, tým presnejšie rozpoznanie.',
    ),
  ),
  _Page(
    Icons.emoji_events,
    tr('Pomenuj ju ako prvý'),
    tr(
      'Ak rybu ešte nikto nechytil, dáš jej meno. Sleduj, kto ju chytil po '
      'tebe, koľko pribrala a kto vedie rebríček revíru.',
    ),
  ),
  _Page(
    Icons.lock_outline,
    tr('Tvoje miesta ostanú tvoje'),
    tr(
      'Z fotky odstránime GPS súradnice skôr, než opustí telefón. Ostatní '
      'vidia len názov revíru. Úlovok môžeš nechať aj „Len pre mňa“.',
    ),
  ),
];

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_page == _pages.length - 1) {
      widget.onDone();
    } else {
      _controller.nextPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final last = _page == _pages.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: widget.onDone,
                child: Text(tr('Preskočiť')),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) {
                  final p = _pages[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 160,
                          height: 160,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                scheme.primaryContainer,
                                scheme.tertiaryContainer,
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(48),
                          ),
                          child: Icon(
                            p.icon,
                            size: 72,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 40),
                        Text(
                          p.title,
                          style: theme.textTheme.headlineMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          p.text,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _pages.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.all(4),
                    width: i == _page ? 24 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == _page
                          ? scheme.primary
                          : scheme.outlineVariant,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _next,
                  child: Text(last ? tr('Začať') : tr('Ďalej')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
