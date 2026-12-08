# Šupina Brain – architektúra rozpoznávania rýb

Cieľ: z fotky boku kapra, amura alebo jesetera povedať, **ktorá konkrétna
ryba to je** (Matilda z Ružinova), alebo že je to **nová ryba**. Mozog sa
učí s každým potvrdeným úlovkom.

## Ako počítač chápe identitu ryby

Kapor nemá meno ani čip, ale má **mapu šupín**. Ich veľkosť, poradie,
nepravidelnosti, chýbajúce a dorastené šupiny a jazvy vytvárajú vzor, ktorý
je pre každú rybu jedinečný a roky sa veľmi nemení. U lysca a hladkého kapra
ide o rozloženie veľkých šupín, u šupináča o drobné nepravidelnosti
v mriežke. Jeseter má štíty (rad kostených platničiek), amur podobnú
mriežku ako šupináč.

Mozog z toho robí **odtlačok** v dvoch vrstvách:

1. **Lokálny odtlačok.** Stovky bodov na hranách a rohoch šupín, každý
   s popisom svojho okolia. Dve fotky tej istej ryby majú veľa zhodných
   bodov **v rovnakom geometrickom usporiadaní**. Usporiadanie je kľúčové:
   rôzne kapre majú podobné šupiny, ale nikdy nie rovnakú mapu.
2. **Globálny odtlačok.** Jeden vektor za celú fotku. Slúži na bleskové
   predvybratie kandidátov z tisícov rýb, aby sa presné (pomalšie)
   overenie robilo len na niekoľkých.

**Identita ryby = množina všetkých jej potvrdených fotiek.** Každý ďalší
úlovok pridá nový pohľad (iné svetlo, iná váha, nová jazva), takže ryba
sa s každým chytením rozpoznáva istejšie.

## Postup rozpoznania

```
fotka z appky
   │  1. zarovnanie: rám ryby (2,4 : 1, hlava vpravo, ľavý bok zrkadlený)
   ▼
výrez boku bez hlavy, chvosta, chrbta a brucha, vyrovnaný jas (CLAHE)
   │  2. odtlačok
   ▼
lokálne body (RootSIFT)  +  globálny vektor (VLAD zo slovníka)
   │  3. predvýber: 25 najpodobnejších fotiek z galérie revíru/druhu
   ▼
geometrické overenie každého kandidáta (RANSAC, posun+otočenie+mierka)
   │  4. skóre = počet overených bodov, najlepšia fotka každej ryby
   ▼
rozhodnutie: skóre ≥ prah → „To je Matilda (istota 97 %)“
             skóre < prah → „Nová ryba – pomenuj ju“
   │  5. rybár potvrdí alebo opraví
   ▼
fotka sa pridá k rybe v galérii (učenie)
```

## Ako sa mozog učí

| Úroveň | Kedy | Čo sa učí |
|---|---|---|
| Galéria | hneď pri každom potvrdení | nová fotka k rybe; bez preučenia, okamžite |
| Prah a istota | každý týždeň | z potvrdení a opráv: aké skóre majú skutočné zhody a aké cudzie ryby (`Brain.calibrate`, cieľ najviac 2 % zámen) |
| Slovník (VLAD) | každý mesiac | vizuálne slová z fotiek rýb v databáze (`Brain.retrain_vocab`) |
| Neurónová sieť | keď bude ~500+ potvrdených rýb | jemné doladenie na našich rybách (fáza 2) |

Každé rozhodnutie rybára je **označený príklad**:

- „To je ona“ = pozitívny pár.
- Výber inej ryby = pozitívny pár plus tvrdý negatív (zámena, ktorú treba
  naučiť).
- „Nová ryba“ = negatív pre všetkých kandidátov.

Preto appka ukladá nielen výsledok, ale aj čo mozog navrhol a čo rybár
zvolil.

## Výsledky v0 na verejnom datasete kaprov

Dataset Zenodo 7214419 (CC BY 4.0): 31 kaprov odfotených v 4 sedeniach
počas viac ako roka, zóny ROI1 (bok pod chrbtovou plutvou) a ROI2.
Simulácia appky: ryby sa zapíšu v 1. sedení, ďalej sa rozpoznávajú
a každý potvrdený úlovok sa pridá do galérie. Spustenie:
`cd brain && python3 -m supina_brain eval <dataset>`.

| | ROI1 top-1 | ROI2 top-1 |
|---|---|---|
| 01→02 | 100 % | 100 % |
| 01→03 (galéria už rástla) | 96,8 % | 93,5 % |
| 01→04 (po roku) | **96,8 %** | **100 %** |

Pre porovnanie: bez učenia (len prvá fotka v galérii) bolo 01→04 len
80,6 %. **Rastúca galéria je to, čo robí mozog lepším.**

Rozpoznanie novej ryby (otvorená množina): 6 rýb, ktoré mozog nikdy
nevidel, + kalibrácia prahu na inej šestici.

| | ROI1 | ROI2 |
|---|---|---|
| prah (overené body) | 18 | 24 |
| známe ryby správne | 100 % (48/48) | 93,8 % (45/48) |
| zámena s inou rybou | 0 | 1 |
| nová ryba správne „nová“ | 100 % (12/12) | 91,7 % (11/12) |

Beh: ~45–65 s na 4 CPU, bez GPU. Jedno rozpoznanie v galérii revíru trvá
okolo 0,5 s.

**Pozor:** dataset sú štúdiové fotky už vyrezaných zón. Fotky z brehu
(odlesky, mokrá ryba, ruka, podložka, rôzny uhol) budú ťažšie, preto
fáza 1 rieši zarovnanie a fáza 2 neurónové siete.

## Test na fotkách z brehu (6. 12. 2026)

32 fotiek od rybárov: kapre (šupináče, lysce), amur, mrena, jeseter, šťuka,
z mobilu, cez deň aj v noci, s rukami, podložkou a tabuľkou pretekov.
Nástroj `label` s automatickým smerom hlavy.

- Vyrezanie ryby fungovalo na všetkých 32 fotkách (aj noc, aj snímka
  obrazovky), občas odrezalo hlavu alebo chvost.
- Tá istá fotka v inej veľkosti (snímka obrazovky z inej appky): **50 bodov**.
- Rôzne ryby: 4–22 bodov (31 dvojíc). Pri starom prahu 15 by si mozog
  pomýlil 13 z nich, väčšinou kapra s iným kaprom alebo aj s amurom či mrenou.
- **Prah zvýšený na 25** (služba aj nástroj). Služba navyše porovnáva len
  rybu rovnakého druhu z toho istého revíru, takže medzidruhové zámeny
  v appke nenastanú.
- Jedna neoverená dvojica s 56 bodmi (dve rôzne fotky kapra šupináča) –
  čaká na potvrdenie od rybára, či je to tá istá ryba.
- Na presný prah treba fotky **tej istej ryby z rôznych úlovkov**; zatiaľ
  máme len jednu istú dvojicu.

## Oprava geometrického overenia (8. 12. 2026)

- Majiteľ potvrdil, že dvojica s 56 bodmi sú **rôzne ryby**. Príčina: mnoho
  šupín jednej ryby sa „zhodovalo“ s jedným bodom druhej, RANSAC našiel
  zdegenerovanú transformáciu s mierkou ≈ 0.
- Oprava v `verify.inliers`: každý bod druhej ryby smie byť partnerom len raz
  a transformácia musí mať mierku 0,6–1,6 a natočenie do 25° (obe strany sú
  normalizované, skutočná zhoda je blízko identity).
- Zenodo ROI1, sedenie 01 vs 02 (30 rýb): pravé páry ostali (medián 59,
  min 21 → 20), cudzie ryby max **21 → 11**. Omyl 56 → **0**.
- Dvojica „tá istá fotka ako snímka obrazovky“ (50 bodov) ostáva 45 – tú
  mozog rozpoznáva správne ako ten istý úlovok.

## Hotové mozgy z Hugging Face (test 5. 12. 2026)

Rovnaký test ako v0 (ROI1, galéria rastie s potvrdeniami), top-1 / top-5:

| Model | licencia | 01→02 | 01→03 | 01→04 | čas/fotka (CPU) |
|---|---|---|---|---|---|
| **Šupina Brain v0** (RootSIFT + overenie) | naša | **100 %** | **96,8 %** | **96,8 %** | ~0,2 s |
| MegaDescriptor-L-384 (BVRA) | CC BY-NC 4.0 – **nie na predaj** | 73,3 / 93,3 % | 67,7 / 82,3 % | 80,6 / 98,4 % | 0,8 s |
| DINOv2-base (Meta) | Apache 2.0 | 41,7 / 73,3 % | 58,1 / 80,6 % | 58,1 / 85,5 % | 0,4 s |
| MiewID-msv3 (Conservation X Labs) | neuvedená | nespustené* | | | |

\* MiewID pri načítaní spúšťa vlastný kód z Hugging Face. Kód je čistý
(len PyTorch a timm), ale spustenie zatiaľ nebolo schválené.

**Záver:** hotové siete bez doladenia rozoznávajú konkrétneho kapra horšie
ako naše geometrické overenie šupín. Sú trénované na zebry, žirafy či
veľryby, nie na mriežku šupín. Hodia sa ako **predvýber** (MegaDescriptor
má top-5 98 %) a ako **základ na doladenie** (fáza 2). Na doladenie
a komerčné použitie je vhodný DINOv2 (Apache 2.0).

Ďalšie použiteľné modely:

- `facebook/sam2.1-hiera-small` (Apache 2.0): vyrezanie ryby z pozadia.
- Detekcia ryby: OWLv2 (Apache 2.0, „fish“ podľa textu), prípadne
  vlastný malý detektor. Modely YOLO od Ultralytics majú licenciu AGPL,
  tie do appky nedáme.

### Prvý test na skutočných fotkách z brehu

4 fotky toho istého lysca (jeden úlovok, rôzne zábery a natočenie) proti
6 iným kaprom z tvojich fotiek. Rybu som vyrezal ručne, ako to urobí
rámček v appke. Fotky nie sú v gite.

| | overené body |
|---|---|
| tá istá ryba (6 párov) | 233, 80, 56, 56, 23, 12 |
| iná ryba (najvyššie skóre z 12 pokusov) | 8 |

Aj na fotkách z brehu sú body jasne oddelené. Najslabší pár (12)
mal rybu výrazne natočenú. Pozor: všetky 4 fotky sú z jedného dňa.
Skutočný test bude ten istý kapor chytený o mesiace neskôr.

## Plán

### Fáza 0 – hotovo (`brain/`)

- `features.py`: výrez boku z rámu appky, CLAHE, RootSIFT.
- `vocab.py`: slovník vizuálnych slov (k-means) a VLAD.
- `verify.py`: párovanie FLANN + geometrické overenie RANSAC.
- `brain.py`: galéria, predvýber, overenie, istota, prah, učenie,
  uloženie.
- `evaluate.py`: chronologická skúška a skúška nových rýb.
- CLI: `eval`, `enroll`, `identify`.

### Fáza 1 – mozog v appke (rozpracované 5. 12. 2026)

Hotovo:

- `segment.py`: OWLv2 nájde rybu, SAM 2.1 vyreže obrys (bez rúk
  a pozadia), os sa otočí vodorovne, hlava doprava podľa boku z appky
  (inak podľa detektora; pri neistote sa porovnajú oba smery).
  Na fotkách z brehu: tá istá ryba 23–140 bodov, cudzie kapre max. 4.
- `service/app.py`: `POST /identify`, `POST /enroll`, cache odtlačkov,
  Dockerfile. Bez tajných kľúčov (token rybára + RLS).
- Tabuľka `match_feedback` a appka: volá mozog (`BRAIN_URL`), ukáže
  istotu a počet bodov, porovná s najpodobnejšou fotkou ryby, pri
  „nová ryba“ ponúkne najbližšie ryby, pri výpadku ručný výber.

- Smer hlavy bez nápovedy: detektor hlavy + tvar tela (koreň chvosta,
  ťažisko). Na 39 fotkách z brehu 33 správne, 0 zle, 6 neistých
  (samotný detektor 28 / 0 / 11).
- `label`: nástroj na označovanie fotiek a kalibráciu prahu.
- Testy (`brain/tests`, umelé šupiny) a GitHub Actions pri každej zmene.

Zostáva: nasadiť službu (hosting) a zostaviť appku s `BRAIN_URL`.

Pôvodný plán:

1. **Služba mozgu**: Python (FastAPI) kontajner. Appka nahrá fotku do
   Supabase Storage, zavolá `POST /identify {catch_id}` a dostane
   kandidátov. Hosting: Fly.io, Railway alebo Hetzner (~5 €/mes.).
   Supabase Edge Functions na OpenCV nestačia. Cloudflare nepoužijeme
   (cotoleti ostáva nedotknuté).
2. **Databáza** (migrácie v `supina`):
   - `fish_prints` (photo_id, fish_id, model_version, features v Storage,
     embedding `vector` cez pgvector);
   - `match_feedback` (catch_id, navrhnutí kandidáti a skóre, voľba
     rybára, čas).
3. Galéria sa delí podľa **revíru a druhu**. Ryba z iného revíru sa hľadá
   až druhým krokom (ryby sa presúvajú, kradnú, vysádzajú).
4. Appka: `SupinaRepository.findMatches` volá službu namiesto náhodnej
   zhody. Pri istote ≥ 90 % ukáže jednu rybu, inak 3 kandidátov
   s porovnaním fotiek vedľa seba.
5. Návod pri fotení: ryba na podložke, bok kolmo k foťáku, bez blesku,
   celá v rámčeku. Kontrola ostrosti a odleskov ešte pred odoslaním.

### Fáza 2 – neurónový mozog (keď budú dáta)

- **Detekcia a segmentácia ryby** (YOLO-seg / SAM): automatický výrez
  a zarovnanie aj bez rámčeka, odstránenie ruky a podložky.
- **Globálny embedding**: predtrénovaný model (DINOv2, MegaDescriptor
  alebo MiewID pre zvieratá) doladený metric learningom (ArcFace,
  triplet) na našich potvrdených pároch. Nahradí VLAD, zvládne aj
  horšie fotky.
- **Učené lokálne body**: ALIKED/DISK + LightGlue namiesto SIFT,
  robustnejšie na odlesky a mokrú rybu. Dá sa spustiť v ONNX na CPU.
- Verzionovanie modelov (`model_version`), každá nová verzia sa najprv
  vyhodnotí na odloženej sade a nasadí len ak je lepšia.
- Neskôr rozpoznanie priamo v telefóne (ONNX/TFLite) aj offline pri vode.

### Čo treba od teba

- **Hosting služby mozgu**: vybrať jednu z možností vyššie.
- **Povoliť `huggingface.co`** v prostredí (a prípadne
  `download.pytorch.org`), aby sa dali stiahnuť predtrénované siete na
  fázu 2.
- **Fotky z brehu so známou identitou** (ideálne tá istá ryba viackrát).
  To sú najcennejšie dáta: na nich sa nastaví prah pre reálne podmienky.
