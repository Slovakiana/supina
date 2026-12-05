# Rozpoznávanie konkrétnych rýb z fotky – prieskum

*Stav k decembru 2026. Zdroje sú na konci dokumentu.*

## Zhrnutie

1. **Pri kaproch je rozpoznávanie podľa šupín vedecky overené.**
   - Ľudia v štúdii z roku 2013 správne spárovali fotky toho istého kapra v 95,76 % prípadov.
   - Automatická metóda (Bekkozhayeva & Cisar, 2022) dosiahla na 32 kaproch:
     - **100 %** pri fotkách z krátkeho obdobia,
     - **asi 80 %** pri fotkách vzdialených mesiace od seba.

   Hlavné príčiny chýb: kapor má veľké šupiny a ich **strata alebo poškodenie** mení vzor.
2. **Pri amuroch a jeseteroch nie je k dispozícii žiadna štúdia** rozpoznávania jedincov.
   Šupiny (pri jeseteroch štítky) sa v literatúre používajú iba na určenie druhu.
   Pre Šupinu to znamená: kapor = jadro, ostatné druhy = experiment.
3. **Žiadna existujúca appka nerozpoznáva konkrétneho kapra z fotky.**
   - Rybárske appky (CarpMarks, CastLog a podobné) určujú iba **druh**.
   - Revíry dnes jedince sledujú **mikročipmi** (napr. CarpChip).

   Je to voľné miesto na trhu.
4. **Najlepšie súčasné metódy kombinujú dva prístupy:**
   - **Lokálne porovnávanie bodov** (ALIKED alebo DISK + LightGlue): hľadá rovnaké
     body vzoru na dvoch fotkách. Funguje bez trénovania. Pri žabách dosiahlo ~98 %,
     kým univerzálne modely mali bez dotrénovania iba 4–9 %.
   - **Globálny „odtlačok“ fotky** (MegaDescriptor, MiewID, DINOv2): rýchly
     predvýber kandidátov. Bez dotrénovania na rybách je však slabý.

   Overený postup: **predvýber cez odtlačok → presné porovnanie bodov s top
   kandidátmi**. Šupina má výhodu, že porovnáva iba v rámci **jedného revíru,
   druhu a boku**, takže kandidátov sú desiatky až stovky.

## Čo z toho plynie pre Šupinu

### Kvalita fotiek (už máme čiastočne)
- **Ten istý bok:** vzor šupín je na každom boku iný. Appka už ukladá bok.
- **Celá ryba, kolmo zboku, bez prstov cez šupiny:** rámček vo foťáku už máme.
- **Vyrezanie ryby z pozadia (segmentácia) a narovnanie osi hlava–chvost:**
  bežný krok pred porovnaním. Robí sa cez SAM alebo YOLO-seg.
- **Mokrá ryba a odlesky** zhoršujú vzor. V návode pri fotení odporúčať tieň alebo rozptýlené svetlo.

### Dáta sú najcennejšie
- Každý **potvrdený úlovok** („To je ona“) je označený príklad pre trénovanie.
  Appka ich zbiera už teraz.
- **Import histórie revírov:** súkromné revíry majú často roky fotiek
  pomenovaných kaprov. Ich nahratie by hneď naplnilo databázu a dalo by sa na nich merať presnosť.
- Verejný dataset kaprov (Cisar a kol., Zenodo) poslúži na prvé testy.

### Navrhovaná architektúra
```
Appka ─ fotka ─▶ Supabase Storage
        │
        └─▶ služba „matcher“ (Python, FastAPI, v cloude)
              1. vyreže rybu (segmentácia) a narovná ju
              2. spočíta odtlačok → uloží do pgvector (Supabase)
              3. predvýber: najbližšie odtlačky v rovnakom revíri/druhu/boku
              4. presné porovnanie bodov (ALIKED + LightGlue) s top ~20
              5. vráti zoradených kandidátov so skóre
        ◀── appka ukáže porovnanie fotiek a rybár potvrdí
```
- Supabase Edge Functions bežia v Deno a modely v PyTorch v nich nespustia.
  Matcher preto pobeží ako samostatná služba (napr. Cloud Run, Fly.io alebo Modal).
- Neskôr sa dá predvýber presunúť do telefónu (LiteRT, balík `flutter_litert`).
  Zostavenie zoznamu kandidátov by tak fungovalo aj bez internetu.

### Postup
1. **Prototyp mimo appky:** na vašich fotkách a datasete kaprov porovnať
   ALIKED+LightGlue, MegaDescriptor a MiewID. Merať, či je správna ryba na 1. mieste a či je v top 5.
2. **Matcher ako služba** s najlepšou kombináciou, napojený na appku.
3. **Dotrénovanie** odtlačku na potvrdených úlovkoch, keď ich bude dosť (stovky).
4. **Rozšírenie** na amury a jesetere podľa nameraných výsledkov.

## Zdroje

**Kapor a ryby všeobecne**
- Huntingford a kol. (2013): Identifying individual common carp using scale pattern, *J. Fish Biology* – [PubMed](https://pubmed.ncbi.nlm.nih.gov/24131343/), [Wiley](https://onlinelibrary.wiley.com/doi/10.1111/jfb.12246)
- Bekkozhayeva & Cisar (2022): Image-Based Automatic Individual Identification of Fish without Obvious Patterns on the Body (Scale Pattern), *Applied Sciences* – [doi:10.3390/app12115401](https://doi.org/10.3390/app12115401)
- Cisar a kol. (2021): Computer vision based individual fish identification using skin dot pattern – [PMC](https://pmc.ncbi.nlm.nih.gov/articles/PMC8376999)
- Data for non-invasive (photo) individual fish identification of multiple species (2023) – [PMC](https://pmc.ncbi.nlm.nih.gov/articles/PMC10293972/), [Zenodo dataset](https://zenodo.org/record/7214419)
- Ziaei a kol. (2025): Image-Based Individual Fish Identification as a Substitute for Invasive Methods, *Reviews in Aquaculture* – [Wiley](https://onlinelibrary.wiley.com/doi/10.1111/raq.70078)
- Prehľad metód identifikácie rýb – [3rswildlife.info](https://3rswildlife.info/id-fish/)

**Datasety a modely na rozpoznávanie jedincov**
- Melops – dataset divých rýb pre re-identifikáciu (2026) – [Nature Scientific Data](https://www.nature.com/articles/s41597-026-07045-1), [Zenodo](https://zenodo.org/records/17404087)
- Contrastive learning pre re-identifikáciu divých rýb – [arXiv 2301.00596](https://arxiv.org/pdf/2301.00596)
- SLAP – re-identifikácia rýb (2026) – [arXiv 2608.08840](https://arxiv.org/pdf/2608.08840)
- Re-identifikácia rýb v rybárskom monitoringu – [arXiv 2512.08400](https://arxiv.org/pdf/2512.08400)
- WildlifeDatasets a MegaDescriptor – [arXiv 2311.09118](https://arxiv.org/abs/2311.09118v2)
- MiewID – multidruhový model re-identifikácie – [arXiv 2412.05602](https://arxiv.org/pdf/2412.05602v1)
- WildFusion – spojenie globálnej a lokálnej podobnosti – [arXiv 2408.12934](https://arxiv.org/pdf/2408.12934)
- Zero-shot ALIKED + LightGlue, ~98 % (žaby) – [arXiv 2601.08798](https://arxiv.org/pdf/2601.08798)
- AnimalCLEF 2025 – [prehľad](https://dspace.zcu.cz/items/9e1b26e4-d85c-4ddf-a9f6-1df22b8fbd27), [stránka súťaže](https://imageclef.org/AnimalCLEF2025); riešenia 2026 – [CEUR-WS](https://ceur-ws.org/Vol-4283/paper332.pdf)
- Wildbook / HotSpotter (open source platforma na foto-identifikáciu) – [GitHub](https://github.com/WildMeOrg/Wildbook)

**Spracovanie fotiek**
- SAM na segmentáciu rýb – [Luke](https://jukuri.luke.fi/bitstreams/0f95a0cf-0e4d-4384-990c-176e8c838fda/download)
- AutoFish dataset a masky – [arXiv 2501.03767](https://arxiv.org/html/2501.03767v1)
- Os hlava–chvost z masky – [arXiv 2605.10449](https://arxiv.org/pdf/2605.10449)

**Nasadenie**
- Supabase Vector (pgvector) – [dokumentácia](https://supabase.com/docs/guides/ai/examples/image-search-openai-clip.md)
- LiteRT pre Flutter – [flutter_litert](https://pub.dev/packages/flutter_litert), [Google blog](https://developers.googleblog.com/litert-the-universal-framework-for-on-device-ai/)

**Trh**
- CarpChip (mikročipy pre revíry) – [carpchip.com](https://carpchip.com/)
- CarpMarks – [carpmarks.com](https://carpmarks.com/), CastLog – [castlog.co.uk](https://castlog.co.uk/)

## Prvý test na verejnom datasete kaprov (december 2026)

Dáta: [Zenodo 7214419](https://zenodo.org/record/7214419) (CC BY 4.0),
31 kaprov, 4 termíny focovania, výrezy šupín z bokov (ROI1, ROI2).
Metóda: SIFT body + overenie geometrie (RANSAC), skript
`research/match_test.py`. Galéria = 1 fotka každej ryby z termínu A,
otázky = 2 fotky každej ryby z termínu B.

| Porovnanie | Správna ryba na 1. mieste | V top 3 |
|---|---|---|
| ten istý termín (01 → 01) | 100 % | 100 % |
| susedné termíny (01 → 02) | 98,3 % | 100 % |
| susedné termíny (02 → 03) | 95,0 % | 100 % |
| susedné termíny (03 → 04) | 98,4 % | 100 % |
| ob termín (01 → 03) | 96,8 % | 100 % |
| prvý → posledný (01 → 04) | 80,6 % | 88,7 % |
| posledný → prvý (04 → 01) | 90,3 % | 95,2 % |
| prvý → posledný, iná časť tela (ROI2) | 79,0 % | 88,7 % |

Záver: vzor šupín kapra je spoľahlivý odtlačok. Keď sa ryba porovnáva
s fotkou z posledného úlovku (tak to appka robí, každý úlovok pridá
fotku), správna ryba je v top 3 v 100 % prípadov. Pri veľkom odstupe
presnosť klesá na ~80–90 %, preto appka ukazuje 3 kandidátov.

Pozor: sú to štúdiové fotky výrezu šupín. Fotky od vody (rôzne svetlo,
uhol, ruky, odlesky) budú ťažšie; ďalší krok je automatický výrez ryby
z fotky a test na reálnych úlovkoch.
