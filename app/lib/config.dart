/// Pripojenie k Supabase projektu „supina“.
///
/// Publishable kľúč je verejný (patrí do appky); dáta chránia pravidlá
/// Row Level Security v databáze. Tajný (service_role) kľúč sem nikdy nepatrí.
const supabaseUrl = 'https://pspcrmvqmspfzxfzqrtd.supabase.co';
const supabasePublishableKey = 'sb_publishable_yUo7zs1AZF9zeedNZFBdDQ_K_9MGOjW';

/// `flutter run --dart-define=DEMO=true` spustí appku s ukážkovými dátami
/// bez servera.
const demoMode = bool.fromEnvironment('DEMO');

/// Adresa služby mozgu Šupiny (rozpoznávanie rýb), napr.
/// `--dart-define=BRAIN_URL=https://supina-brain.fly.dev`.
/// Bez nej appka použije skúšobné (náhodné) rozpoznávanie.
const brainUrl = String.fromEnvironment('BRAIN_URL');
