# Šupina Brain

Rozpoznávanie konkrétnej ryby podľa vzoru šupín. Architektúra a výsledky:
[`docs/mozog-architektura.md`](../docs/mozog-architektura.md).

```bash
pip install -r requirements.txt
python3 -m supina_brain eval /cesta/k/zenodo-7214419/extracted
python3 -m supina_brain enroll galeria.pkl matilda foto.jpg
python3 -m supina_brain identify galeria.pkl nova_fotka.jpg
```
