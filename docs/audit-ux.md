# Audit: čo pridať, aby bola Šupina príjemná a „živá“

Stav k 5. 12. 2026 (verzia 0.3.0). Živá databáza: 1 rybár, 1 revír,
2 ryby, 2 úlovky.

## Diagnóza: prečo appka pôsobí prázdne

1. **Sociálna appka bez ľudí.** Feed, rebríčky aj „kto chytil moju rybu“
   ožijú až s ďalšími rybármi. Prvý používateľ nemá čo pozerať.
2. **Málo hodnoty pre jedného rybára.** Appka zatiaľ nič nedá, kým
   nepridáš úlovok, a úlovok má len fotku, váhu a dĺžku.
3. **Žiadny dôvod vrátiť sa.** Nič ťa neupozorní (notifikácie), nie sú
   ciele ani výzvy, nie je čo objavovať.
4. **Prázdne revíry.** Revír si musí každý zadať sám.

Riešenie v poradí: najprv hodnota pre jednotlivca (denník), potom
obsah od prvého dňa (revíry), potom dôvody vrátiť sa (notifikácie,
odznaky), potom komunita a zarábanie (preteky, správcovia revírov, Art).

## 1. Rýchle výhry (dni)

| # | Funkcia | Prečo |
|---|---|---|
| 1 | **Domovská obrazovka „Moja sezóna“** namiesto prázdneho feedu pre nového rybára: počet úlovkov, rýb, osobný rekord, posledné úlovky, najbližší cieľ („ešte 2,3 kg do 20 kg klubu“) | Appka je užitočná aj pre jedného človeka |
| 2 | **Počasie k úlovku automaticky**: teplota, tlak a jeho trend, vietor, oblačnosť, fáza mesiaca (Open-Meteo, zadarmo, bez kľúča) | Kaprári to riešia; o rok má každý vlastnú štatistiku „kedy beru“ |
| 3 | **Viac údajov o úlovku** (voliteľné): nástraha/boilie, montáž, hĺbka, vzdialenosť, čas záberu, „pustená späť“ | Z appky sa stáva rybársky denník |
| 4 | **Výpočet váhy z dĺžky**, keď nie je váha (podľa druhu) | Menej prázdnych polí |
| 5 | **Zdieľať úlovok ako obrázok** (Instagram story, WhatsApp) s fotkou, menom ryby a mierami; využije sa engine zo Šupina Art | Bezplatná reklama, noví používatelia |
| 6 | **Pozvi parťáka**: odkaz na revír alebo na rybu („Chytil som Matildu, si na rade“) | Rieši sa tým, že je appka prázdna |
| 7 | **Úprava úlovku** (teraz sa dá len zmazať) a **premenovanie ryby** tým, kto ju pomenoval | Základná vec, ktorá teraz chýba |
| 8 | **Kostry pri načítaní, lepšie chybové hlásenia, offline fronta** (úlovok sa uloží a nahrá, keď je signál) | Pri vode býva slabý signál |

## 2. Dôvody vrátiť sa (1–3 týždne)

| # | Funkcia | Prečo |
|---|---|---|
| 9 | **Notifikácie** („Tvoju rybu Matildu práve chytil Peter, 15,8 kg“, lajky, komentáre, nová ryba v revíri) | Najsilnejší háčik celej appky |
| 10 | **Sledovať rybu alebo rybára** a feed „Sledovaní“ | Feed bude zaujímavý |
| 11 | **Odznaky a míľniky**: prvá pomenovaná ryba, 10/15/20/25 kg klub, nočný úlovok, 5 revírov, ryba chytená 5×, zimný úlovok | Ciele, ktoré sa dajú zbierať |
| 12 | **Sezónne a mesačné rebríčky** revíru, „Ryba mesiaca“ | Stále nový obsah |
| 13 | **Hľadanie** rýb, rybárov a revírov | Pri viac ako pár desiatkach položiek nutné |

## 3. Obsah od prvého dňa (1–2 týždne)

| # | Funkcia | Prečo |
|---|---|---|
| 14 | **Predvyplnený zoznam revírov**: zväzové revíry SRZ (číslo, názov, okres) a známe súkromné jazerá | Rybár si vyberie, nemusí zakladať |
| 15 | **Mapa revírov**: kde sú, koľko rýb tam pozná appka, aktivita. Presné miesta úlovkov zostanú súkromné | Objavovanie |
| 16 | **Import histórie revíru**: správca nahrá staré fotky s tabuľou, appka z nich prečíta váhu, dĺžku a dátum | Každá ryba má hneď históriu |

## 4. Komunita a zarábanie (mesiac a viac)

| # | Funkcia | Prečo |
|---|---|---|
| 17 | **Režim pretekov** (napr. Fuňoriál): tímy, lovné miesta, digitálna tabuľa namiesto papierovej, živé výsledky, rozhodca potvrdzuje úlovky | Presne zodpovedá fotkám z pretekov; organizátori môžu platiť |
| 18 | **Účet správcu revíru**: profil jazera, pravidlá, cenník, rezervácia lovných miest, zoznam rýb jazera | Zarábanie od súkromných revírov |
| 19 | **Šupina Art: objednávka** trička alebo mikiny cez dodávateľa (Printful, Printify, Gelato) | Priamy príjem |
| 20 | **Skutočné rozpoznávanie** ryby z fotky (viď `rozpoznavanie-ryb.md`) | Hlavná funkcia |

## 5. Povinné pred zverejnením v obchodoch

Ak to chýba, Apple aj Google appku odmietnu:

- **Zmazanie účtu priamo v appke**: vyžaduje Apple aj Google.
- **Nahlásenie obsahu a zablokovanie používateľa**: Apple vyžaduje pri
  obsahu od používateľov (pravidlo 1.2).
- **Zásady ochrany súkromia** (odkaz v appke aj v obchode) a súhlas
  s podmienkami pri registrácii.
- **Prihlásenie cez Apple**, ak bude Google prihlásenie (pravidlo 4.8).

## Odporúčané poradie

1. Moja sezóna, počasie, viac údajov o úlovku, úprava úlovku (#1–4, #7)
2. Zdieľanie úlovku ako obrázok a pozvanie parťáka (#5–6)
3. Povinné veci pre obchody (časť 5)
4. Notifikácie a odznaky (#9, #11)
5. Revíry SRZ a mapa (#14–15)
6. Režim pretekov (#17)
