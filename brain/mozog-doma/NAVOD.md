# Mozog Šupiny doma – návod

Mozog beží na tvojom počítači (Windows, grafická karta NVIDIA). Začína s **prázdnou pamäťou**:

1. **Prijíma úlovky.** Fotky dávaš do priečinka `SupinaMozog\inbox`. Mozog na každej nájde rybu, vyreže ju (bez ľudí a okolia), skontroluje kvalitu a uloží si dva odtlačky:
   - **odtlačok šupín** (body vzoru a ich poloha, porovnáva sa geometricky),
   - **neurónový odtlačok** (naša vlastná sieť, 8 dlaždíc boku × 256 čísel).
2. **Rozmýšľa.** Po každých nových fotkách porovná všetky úlovky medzi sebou, aj staré so starými, a navrhne páry „možno tá istá ryba“.
3. **Pýta sa ťa.** V paneli vidíš dva výrezy vedľa seba a rozhodneš: *tá istá* / *iná* / *neviem*. Z potvrdených párov skladá ryby (A = B a B = C → jedna ryba).
4. **Učí sa.** V noci (1:00 – 6:00), keď pribudlo aspoň 20 úlovkov alebo 5 rozhodnutí:
   - **samo-učenie** zo všetkých úlovkov (netreba vedieť, ktorá ryba je ktorá),
   - **učenie z tvojich potvrdení** (najcennejšie),
   - **učenie od geometrie**: veľmi silné zhody šupín (25+ bodov) berie pri učení ako tú istú rybu aj bez tvojho kliknutia; ako potvrdenú rybu ich však nikdy nezapíše a tvoje „iná ryba“ má vždy prednosť,
   - **pripomínanie** verejných kaprov, aby nezabudol, čo už vie.
5. **Nový model nikdy nenasadí sám.** Porovná ho so starým (na potvrdených rybách, ktoré pri učení nevidel, a na verejných kaproch) a odporučí. Nasadíš ho ty jedným klikom v paneli.

Fotky ostávajú u teba. Nič sa neposiela na internet (okrem jednorazového stiahnutia modelov a verejných fotiek kaprov pri inštalácii).

## Inštalácia (raz, ~20 minút)

1. Nainštaluj **Git**: <https://git-scm.com/download/win> (všetko nechaj predvolené).
2. Otvor **PowerShell** a stiahni projekt:
   ```
   cd $HOME
   git clone https://github.com/Slovakiana/supina
   cd supina
   git checkout mozog-doma
   ```
3. Spusti inštaláciu:
   ```
   powershell -ExecutionPolicy Bypass -File brain\mozog-doma\instaluj.ps1
   ```
   Nainštaluje Python 3.12 (ak chýba), PyTorch pre grafickú kartu a stiahne modely na vyrezanie ryby. Na konci musí napísať `Grafická karta: NVIDIA GeForce RTX 3060 Ti`.
4. V priečinku `brain\mozog-doma` dvojklik na **`1-zaklad.bat`** – naučí sieť základ na verejných fotkách kaprov (stiahne ~780 MB, na 3060 Ti trvá pár minút). Stačí raz.

## Každodenné používanie

- **`0-zapni-vsetko.bat`** – jedným dvojklikom zapne mozog, panel aj prezentáciu (tri okná, nechaj ich otvorené) a otvorí v prehliadači `http://127.0.0.1:8501` a `http://127.0.0.1:8502/zive.html`.
- **`2-mozog.bat`** – mozog beží (nechaj okno otvorené). Každú minútu pozrie do `inbox`.
- **`3-panel.bat`** – otvorí panel v prehliadači (`http://127.0.0.1:8501`, iba tento počítač):
  - *Prehľad* – čísla, tlačidlá „Spracovať inbox“ a „Rozmýšľať teraz“,
  - *Návrhy* – páry na potvrdenie,
  - *🔍 Porovnať* – vyberieš ľubovoľné dva úlovky a mozog ukáže všetky dôkazy:
    prvé oči (SIFT), druhé oči na rozvinutom tele a podobnosť našej siete,
    s čiarami medzi zhodnými šupinami. Nič sa nezapíše, kým neklikneš.
  - *Ryby* – ryby potvrdené z viacerých úlovkov,
  - *Úlovky* – všetky výrezy, odmietnuté fotky a dôvod, ručné spojenie dvoch úlovkov,
  - *Učenie* – „Učiť sa teraz“, kandidáti, nasadenie / zamietnutie,
  - *Denník* – čo mozog robil.
- **`4-prezentacia.bat`** – **prezentácia na celú obrazovku** (televízor, projektor):
  `http://127.0.0.1:8502/zive.html`, v prehliadači stlač **F11**. Vľavo živý mozog, vpravo
  sa každých 11 s striedajú karty: posledný úlovok a jeho najbližší v pamäti, spoznané ryby
  so zelenými čiarami zhodných šupín, návrhy čakajúce na potvrdenie, sila dôkazov a generácie
  siete. Keď príde nová fotka, karta sa hneď prepne na ňu. Šípky ← → listujú, `f` = celá obrazovka.
  Ide aj bez tohto okna, priamo z panelu (tlačidlo „Prezentačný režim“). Pre televízor v domácej
  sieti: `python -m supina_home prezentacia --adresa 0.0.0.0` a otvor adresu počítača na porte 8502.
  Na obrazovke sú len výrezy rýb, nikdy celé fotky s ľuďmi.
- **`stav.bat`** – stručný stav v okne.

Fotky kopíruj do `C:\Users\<ty>\SupinaMozog\inbox` (podpriečinky smú byť). Ten istý súbor druhýkrát nespracuje.

## Druhé oči a rozvinutie tela

Okrem prvých očí (body šupín SIFT) má mozog **druhé oči**: hotové siete na
hľadanie a párovanie bodov (ALIKED + LightGlue). Pozerajú sa na **rozvinuté
telo** – rybu prepočítanú do súradníc tela (koreň chvosta → hlava,
chrbát → brucho), takže rast, zhrubnutie a ohnutie v rukách nevadí.
Zhoda sa ráta, len keď spárované body ležia na **tom istom mieste tela**.
Tak spozná aj rybu po rokoch a z menších fotiek. Rozhoduje stále náš mozog
(prahy z našej skúšobnej sady) a ty.

Po aktualizácii (`git pull`) spusti znova `instaluj.ps1` – doinštaluje druhé
oči a stiahne ich váhy (overené odtlačkom SHA-256). Pri prvom rozmýšľaní si
mozog druhými očami raz prezrie všetky staré úlovky (pár minút).

## Dobré fotky

- celý bok ryby, ostro, bez silného odlesku,
- jedna ryba na fotke,
- kapra treba chytiť **viackrát**, aby mal mozog čo nájsť; najlepšie od rôznych ľudí, v rôzne dni.

## Príkazy (pre pokročilých)

```
cd $HOME\supina\brain
.venv-mozog\Scripts\python -m supina_home stav
.venv-mozog\Scripts\python -m supina_home modely
.venv-mozog\Scripts\python -m supina_home prijmi
.venv-mozog\Scripts\python -m supina_home rozmyslaj
.venv-mozog\Scripts\python -m supina_home navrhy
.venv-mozog\Scripts\python -m supina_home potvrd 12 37 same
.venv-mozog\Scripts\python -m supina_home uc-sa
.venv-mozog\Scripts\python -m supina_home schval <prvé znaky SHA>
```

Iný dátový priečinok: `--home D:\Mozog` alebo premenná `SUPINA_HOME`.

## Záloha

Všetko, čo sa mozog naučil, je v `SupinaMozog` (databáza `mozog.sqlite`, `modely\`, `vyrezy\`). Zálohuj celý priečinok (napr. na externý disk). **Nedávaj ho na verejné miesta** – sú v ňom výrezy tvojich úlovkov a naše vlastné natrénované váhy.

## Čo mozog zatiaľ nevie

- Presnosť na fotkách z brehu sa ukáže až s potvrdenými úlovkami; základ je naučený na štúdiových výrezoch.
- Ľavý a pravý bok tej istej ryby sú iný vzor – spojí ich len človek (ručné spojenie).
- Rozhoduje vždy človek. Mozog navrhuje, nikdy sám nezapíše, že ide o tú istú rybu.
