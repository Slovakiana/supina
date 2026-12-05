# Šupina – pravidlá pre prácu na projekte

## Backend: Supabase
- Projekt **`supina`** (ref `pspcrmvqmspfzxfzqrtd`, Frankfurt).
- V tej istej Supabase organizácii je aj iný projekt **„Funorial 2026“**.
  Ten nikdy nemeň, nečítaj z neho dáta ani na ňom nespúšťaj SQL.
- Každú zmenu schémy aplikuj ako migráciu a ulož ju aj do `supabase/migrations/`
  (`<verzia>_<nazov>.sql`, verzia podľa `list_migrations`).
- Po zmenách skontroluj bezpečnostné odporúčania (security advisors).
- Do appky patrí iba publishable kľúč, nikdy nie service_role kľúč.

## Cloudflare
Na Cloudflare účte používateľa beží projekt **cotoleti**
(Workery `cotoleti` a `cotoleti-app`). Šupina Cloudflare nepoužíva.
Na nič na Cloudflare nesiahaj bez výslovného súhlasu používateľa.

## Appka
- Flutter v `app/`. Pred commitom spusti `flutter analyze` a `flutter test`.
- `flutter run --dart-define=DEMO=true` spustí appku s ukážkovými dátami bez servera.
- Rozpoznávanie: mozog Šupiny v `brain/` (Python: OWLv2 + SAM 2 vyrezanie, RootSIFT +
  geometrické overenie), služba `brain/service/app.py`, architektúra v `docs/mozog-architektura.md`.
  Appka ho volá, ak je zostavená s `--dart-define=BRAIN_URL=...`; inak je zhoda náhodné demo.
  Voľby rybárov sa ukladajú do tabuľky `match_feedback` (učenie mozgu).
  Zmeny mozgu over cez `cd brain && python3 -m supina_brain eval <dataset>`.
