# Šupina Brain Lab v1

Samostatný experimentálny webový mozog bez Supabase. Využíva existujúce RootSIFT/RANSAC a voliteľnú segmentáciu OWLv2 + SAM2. Potvrdené fotografie tvoria rastúcu galériu; váhy neurónovej siete sa zatiaľ netrénujú.

## Spustenie
Z koreňa repozitára:
```sh
docker build -f brain/lab/Dockerfile -t supina-lab brain
docker volume create supina-lab-data
docker run --rm -p 127.0.0.1:8501:8501 -v supina-lab-data:/data supina-lab
```
Otvoriť http://localhost:8501. Na vzdialenom serveri použiť SSH tunel (ssh -L 8501:127.0.0.1:8501 user@server). Nevystavovať priamo internetu: verzia nemá vlastné prihlasovanie. Prvý automatický import potrebuje prístup na Hugging Face a dostatok RAM/disku na modely. Ručný výrez modely nepotrebuje.

## Práca
1. Nahraj dávku fotografií rovnakého druhu, anatomického boku a orientácie. Pri výrezoch používaj rovnakú zónu a orientáciu.
2. V Overenie identity vyber fotku, prezri kandidátov a potvrď identitu, vytvor nového jedinca alebo ponechaj neistý prípad.
3. Na prepojenie oboch bokov vyber existujúcu známu identitu manuálne, iba ak ju poznáš. Automatické porovnávanie je len v rovnakom druhu, boku a režime výrezu.
4. Pravidelne zálohuj SQLite cez Export. Obnova: pri vypnutom kontajneri nahraď /data/lab.sqlite3 zálohou a odstráň staré WAL/SHM súbory.

Skóre je počet geometricky overených bodov, nie kalibrovaná pravdepodobnosť. Slabé skóre neznamená automaticky novú rybu. Prvá verzia pre jedného operátora, lineárne prehľadáva galériu, nemá API pre mobil, vlastný tréning ani automatické zlučovanie. Importuje upravené JPEG bez EXIF, originály archivuj osobitne. Pred produkciou overiť na reálnych opakovaných úlovkoch a otestovať Docker/modely. Fotky nezverejňovať v GitHube.
