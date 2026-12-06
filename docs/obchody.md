# Šupina v Google Play a App Store

Podklady na zverejnenie. Texty skopíruj do konzoly obchodu.

## Názov a krátky popis

- **Názov:** Šupina – rybársky denník
- **Krátky popis (Google Play, max. 80 znakov):**
  Spozná konkrétnu rybu podľa šupín. Pomenuj ju a sleduj, kto ju chytil.
- **Podnadpis (App Store, max. 30 znakov):** Ryby spoznané podľa šupín
- **Kategória:** Šport (Google Play) / Sports (App Store)
- **Kľúčové slová (App Store):** kapor,rybárčina,úlovok,lysec,amur,jeseter,revír,denník,rybár,šupiny

## Dlhý popis

Chytil si kapra a zaujíma ťa, či ho už niekto chytil pred tebou? Šupina to
zistí z fotky.

Každý kapor, amur či jeseter má na boku jedinečný vzor šupín, ako odtlačok
prsta. Šupina porovná fotku tvojho úlovku s rybami z toho istého revíru a
povie ti, či je to známa ryba, alebo úplne nová. Novú rybu pomenuješ ty.

**Čo Šupina vie**

- Spozná konkrétnu rybu podľa šupín a ukáže, kto ju chytil pred tebou.
- Novú rybu pomenuješ a zostane pod tvojím menom.
- Rast ryby: graf váhy a dĺžky pri každom ďalšom úlovku.
- Moja sezóna: osobný rekord, koľko chýba do ďalšieho klubu, najlepšia
  nástraha a mesiac.
- Denník: nástraha, montáž, hĺbka, či si rybu pustil. Počasie, tlak a fázu
  mesiaca doplní sama.
- Úlovok uložíš aj bez signálu, odošle sa, keď bude spojenie.
- Upozornenie, keď niekto chytí tvoju rybu.
- Zdieľanie úlovku ako obrázok na Instagram, WhatsApp či Facebook.
- Šupina Art: obraz tvojej ryby na tričko alebo na stenu.
- Revíry: súkromné aj zväzové vody, rebríčky a rekordy, pravidlá revíru
  (horná lovná miera kapra).
- Tvoje miesta ostanú tajné: pozadie fotky sa rozmaže, poloha sa nezverejní.
- Overená ryba: váha musí sedieť s rastom ryby, nafúknuté váhy sa do
  rekordov nepočítajú.
- Export sumára úlovkov do tabuľky (podklad na prepis do sumára).
- Bez reklám.

Šupina nenahrádza rybársky lístok ani povolenku. Dodržiavaj pravidlá revíru
a s rybou zaobchádzaj šetrne.

## Iné krajiny (Nemecko, Rakúsko, Švajčiarsko)

V Nemecku a Švajčiarsku je „chyť a pusť“ ako cieľ lovu právne citlivý
(zviera sa nesmie zbytočne trápiť). Pre tieto obchody:

- nepíš „catch & release“ ani „pustená späť“ ako hlavný zmysel appky;
  zdôrazni denník, rast ryby, revíry a starostlivosť o rybu;
- v nemeckom popise radšej „Fangbuch“, „Wiedererkennung“, „Gewässer“;
- pred spustením v DE/CH si pravidlá over (napr. u miestneho zväzu).

## Obrázky

- **Ikona:** `app/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png`
  (Google Play chce 512 × 512, zmenši ju).
- **Obrazovky:** `store/screenshots/` (1080 × 2340, ukážkové dáta);
  s popiskom hore sú v `store/screenshots/popis/` (tie odporúčam do obchodu).
  Znova ich vyrobíš príkazom:

  ```bash
  cd app && SCREENSHOTS=1 SCREENSHOTS_DIR=../store/screenshots flutter test test/store_screenshots_test.dart
  ```

  Lepšie pôsobia obrazovky so skutočnými fotkami úlovkov. Odfoť ich v appke
  (bez ľudí, ktorí nesúhlasili so zverejnením).
- **Hlavný obrázok Google Play (1024 × 500):** zatiaľ chýba.

## Údaje a súkromie

- **Zásady ochrany súkromia:**
  https://github.com/Slovakiana/supina/blob/main/docs/zasady-ochrany-sukromia.md
- **Zmazanie účtu:** v appke Profil → Nastavenia → Zmazať účet. Google Play
  chce aj webový odkaz; dovtedy uveď e-mail z zásad.

**Bezpečnosť údajov (Google Play) / App Privacy (App Store)**

| Údaj | Zbiera sa | Prečo | Zdieľa sa s tretími stranami |
| --- | --- | --- | --- |
| E-mail | áno | prihlásenie | nie |
| Meno / prezývka | áno | profil v appke | nie |
| Fotky | áno | úlovky, rozpoznanie ryby | nie |
| Približná poloha | používa sa, neukladá sa | počasie pri úlovku | Open-Meteo (len súradnice zaokrúhlené na ~1 km) |
| Obsah od používateľa (komentáre) | áno | funkcia appky | nie |
| Reklama, sledovanie | nie | – | – |

- Údaje sú šifrované pri prenose (HTTPS).
- Používateľ môže požiadať o zmazanie údajov (zmazanie účtu v appke).
- **Vekové hodnotenie:** obsah od používateľov (komentáre, fotky) s
  nahlasovaním a blokovaním. Bez násilia, hazardu a nákupov.

## Podpisový kľúč (Android)

Kľúč vytvor na svojom počítači a nikomu ho nedávaj. Ak ho stratíš, novú
verziu appky už pod tým istým menom nevydáš (pri Play App Signing ho vie
Google obnoviť).

```bash
keytool -genkey -v -keystore ~/supina-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias supina
```

Potom vytvor `app/android/key.properties` (je v `.gitignore`):

```properties
storeFile=/cesta/k/supina-upload.jks
storePassword=tvoje-heslo
keyAlias=supina
keyPassword=tvoje-heslo
```

Balík pre Google Play zostavíš takto (`--obfuscate` zmenší a zneprehľadní
kód; súbory v `build/symbols` si odlož, sú potrebné na čítanie hlásení o
pádoch):

```bash
cd app && flutter build appbundle --release --obfuscate --split-debug-info=build/symbols --dart-define=CONTACT_EMAIL=tvoj@email.sk
```

Bez podpisového kľúča tento príkaz zámerne zlyhá. Google Play z balíka sám
pripraví menšie APK pre každý typ telefónu. Na skúšanie mimo obchodu zostav
menšie APK pre bežné telefóny (64-bit ARM):

```bash
cd app && flutter build apk --release --split-per-abi --target-platform android-arm64
```

Výsledok je v `app/build/app/outputs/bundle/release/app-release.aab`.

## Pred zverejnením skontroluj

- [ ] Kontaktný e-mail v zásadách (`CONTACT_EMAIL`).
- [ ] Ochrana pred uniknutými heslami v Supabase.
- [ ] Mozog beží na serveri a appka je zostavená s `BRAIN_URL`.
- [ ] ID appky `sk.supina.supina`: po zverejnení sa nedá zmeniť.
- [ ] Účet vývojára Google Play (jednorazovo 25 USD) a Apple Developer
      (99 USD ročne).
