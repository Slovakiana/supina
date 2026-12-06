# Šupina Brain

Rozpoznávanie konkrétnej ryby podľa vzoru šupín. Architektúra a výsledky:
[`docs/mozog-architektura.md`](../docs/mozog-architektura.md).

```bash
pip install -r requirements.txt
python3 -m supina_brain eval /cesta/k/zenodo-7214419/extracted
python3 -m supina_brain enroll galeria.pkl matilda foto.jpg
python3 -m supina_brain identify galeria.pkl nova_fotka.jpg
```

## Služba pre appku

```bash
pip install -r requirements-service.txt
uvicorn service.app:app --host 0.0.0.0 --port 8080
# alebo
docker build -t supina-brain . && docker run -p 8080:8080 -v supina-prints:/data supina-brain
```

- `POST /identify` (multipart: `photo`, `water_id`, `species`, `side`; hlavička
  `Authorization: Bearer <token rybára>`) → kandidáti alebo nová ryba.
- `POST /enroll` `{"catch_id": ...}` → predpočíta odtlačok nového úlovku.
- Nepotrebuje tajné kľúče (verejný Supabase URL a publishable kľúč, platí RLS).
- Nároky: ~2 GB RAM, 2 CPU; jedno rozpoznanie ~5–10 s na CPU.

Appka: `flutter build apk --dart-define=BRAIN_URL=https://<adresa služby>`.

## Označovanie fotiek (dáta pre mozog)

```bash
python -m supina_brain label ~/fotky/revir --head left
```

- Každú fotku vyreže, porovná všetky dvojice a navrhne skupiny „tá istá ryba“.
- Výstup je v `~/fotky/revir/supina-label/`:
  - `report.html`: náhľady skupín a 3 najbližšie fotky so skóre.
  - `labels.csv`: návrh označení.
  - `pairs.csv`: všetky dvojice.
- V `labels.csv` oprav stĺpec `fish` (rovnaké meno = rovnaká ryba, prázdne = vynechať) a spusti príkaz znova.
- Druhé spustenie trvá sekundy (výrezy sú v cache) a zapíše `calibration.json` s odporúčaným prahom a sklonom pre službu.
- Kým nie je aspoň 50 porovnaní rôznych rýb, prah neklesne pod 12.
- `--head` je smer hlavy na fotkách (`left` = ľavý bok, ako ho hlási appka). `auto` smer odhadne z detektora hlavy a tvaru tela (na 39 fotkách z brehu 33 správne, 0 zle, 6 neistých; pri neistých porovná oba smery).
- Testy mozgu: `python -m pytest -q` (bez modelov, pár sekúnd).

Fotky aj výstup nechaj mimo gitu (`supina-label/` je v `.gitignore`): sú na nich ľudia.
