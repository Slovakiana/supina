# Druhé oči a rozvinutie tela (december 2026)

## Problém
Päť fotiek tej istej zrkadlovky (roky od seba, deň aj noc s bleskom, malé
fotky 300–640 px, ryba za ten čas zhrubla). Prvé oči (RootSIFT + podobnostná
transformácia) dali 0–8 bodov, prah návrhu je 21 → mozog nenavrhol nič.

## Čo sme skúsili
1. **Naučené body a párovanie** (ALIKED BSD-3 + LightGlue Apache 2.0) na celom
   výreze s afinným overením. Verejné kapre (sedenie 01 vs 04): tá istá ryba
   medián 327 bodov, ale cudzie raz až 92 (pravidelná mriežka šupín sa dá
   spárovať aj medzi rôznymi rybami). Pri bezpečnom prahu zhruba rovnaký
   záchyt ako SIFT. Zrkadlovka: stále ~0. Samotné „lepšie oči“ nestačili.
2. **Rozvinutie tela (náš nápad, `supina_home/body.py`)**: výrez sa prepočíta do
   súradníc tela (u: koreň chvosta → hlava, v: chrbát → brucho). Obrys tela je
   robustná hladká krivka (polynóm 4. stupňa, plutvy a ruky sa vyhodia). Rast,
   zhrubnutie a ohnutie v rukách tým zmiznú.
3. **Overenie „to isté miesto na tele“** (`deep.inlier_mask`): spárované body
   sa rátajú, len ak ležia na rovnakom mieste tela (spoločný posun ≤ 10 % dĺžky
   a 15 % výšky, potom každý bod do 4 % / 8 %).

## Výsledok (2 + 3, druhé oči na rozvinutom tele)

| pár zrkadlovky | prvé oči | druhé oči na rozvinutom tele |
|---|---|---|
| z3–z4 | 8 | 157–161 |
| z2–z4 | 2 | 130–136 |
| z2–z3 | 4 | 93–100 |
| z1–z5 (obe nočné) | 0 | 47–48 |
| ostatné páry (deň vs. noc) | 0–7 | 0–4 |
| cudzie ryby (90 párov: zrkadlovka × súťaž, súťaž × súťaž) | max 12 | **max 13** |

Prahy (V3): `DEEP_MAYBE = 30`, `DEEP_STRONG = 60` (think.py). Celý mozog na piatich
fotkách: 3 silné návrhy + 1 možný, presne páry tej istej ryby, žiadny cudzí.

## Čo ostáva
- Deň vs. noc s bleskom sa zatiaľ nespája (z1/z5 ↔ z2/z3/z4).
- Cudzích párov bolo v rýchlom teste len 90; bezpečnosť prahu overiť na
  celom mozgu (53 úlovkov zo súťaže, 1 378 párov) a neskôr na väčšej pamäti.
- Rozvinutie predpokladá hlavu vpravo (zarovnanie z vyrezania); pri neistom
  smere sa skúša aj zrkadlo.

## V4 (vyladenie)
V3 bola prísna (kapor 2-3 a 1-5 stratené). Ladenie na uložených párovaniach
(5 fotiek zrkadlového kapra + 53 súťažných úlovkov, 1376 cudzích párov):
- istota 0,35, tolerancia 0,04/0,08, mriežka α=0,5 → cudzie max 17,
  kapor 2-4 94, 3-4 86, 2-3 37, 1-5 18; potvrdené 117 a 876.
Prahy V4: `DEEP_MAYBE = 25`, `DEEP_STRONG = 50`.
