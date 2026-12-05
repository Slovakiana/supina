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
