# Šupina

Rybárska appka pre Android a iOS: rybár odfotí úlovok a appka podľa šupín
rozpozná **konkrétnu rybu**. Ukáže, kto ju kedy chytil a v akých mierach.
Kto ju chytí ako prvý, môže ju pomenovať. Funguje pre súkromné revíry aj zväzové vody.

## Štruktúra

- `app/`: Flutter aplikácia (Android + iOS)
- `supabase/migrations/`: schéma databázy v Supabase (tabuľky, pravidlá prístupu, úložisko fotiek)

## Stav

- [x] Kostra appky: prihlásenie menom, feed úlovkov, revíry, profil ryby,
      pridanie úlovku s fotkou, potvrdenie zhody a pomenovanie novej ryby
- [x] Backend v Supabase: registrácia e-mailom, zdieľané revíry, ryby a úlovky, fotky
- [x] Foťák s obrysom ryby (bok podľa smeru hlavy)
- [x] Detail úlovku, „páči sa mi“, komentáre, mazanie vlastného úlovku
- [x] Rebríčky revíru, graf váhy a galéria ryby, profily rybárov so štatistikami
- [x] Nový dizajn (Material 3, tmavý režim, karty vo feede, onboarding, porovnanie zhody vedľa seba)
- [x] Prehľad výskumu rozpoznávania rýb: [docs/rozpoznavanie-ryb.md](docs/rozpoznavanie-ryb.md)
- [x] Šupina Art: obraz z fotky ryby na potlač (3 štýly, 4 pozadia, PNG 4500 × 5400)
- [ ] Objednávanie potlače u dodávateľa
- [x] Mozog Šupiny: vyrezanie ryby (OWLv2 + SAM 2), odtlačok šupín, služba
      `brain/service`, spätná väzba `match_feedback`, appka napojená cez `BRAIN_URL`
      ([docs/mozog-architektura.md](docs/mozog-architektura.md))
- [ ] **Nasadiť mozog**: vybrať hosting (Hetzner ~5 €/mes. alebo Fly.io/Railway),
      overiť Docker build, zostaviť APK s `BRAIN_URL`. Dovtedy je v appke demo zhoda.
- [ ] Zapnúť v Supabase ochranu pred uniknutými heslami (Auth → Password security)
- [ ] MiewID: vyskúšať (treba povoliť spustenie jeho kódu) a zistiť licenciu
- [ ] Prihlásenie cez Google / Apple

## Vývoj

```bash
cd app
flutter test
flutter build apk --release
```

iOS build (`flutter build ios`) treba spustiť na Macu s Xcode.
