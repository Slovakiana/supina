# Mozog Šupiny na vlastnom PC (Windows + Tailscale Funnel)

Appka volá mozog cez `BRAIN_URL` (iba https). Tu beží služba `brain/service`
na PC s GPU a Tailscale Funnel ju sprístupní na stálej adrese
`https://<pc>.<tailnet>.ts.net`.

## Čo služba robí

`POST /v2/identify` vyreže rybu (OWLv2 + SAM 2), porovná ju s úlovkami revíru
zo Supabase dvoma nezávislými signálmi a vráti kandidátov na ručné potvrdenie:

- `geometric_score` – počet geometricky overených bodov šupín (RootSIFT + RANSAC),
- `neural_similarity` – kosínus kaprieho encodera (len kapor/sazan, GPU),
  výrezy ROI1/ROI2 podľa Bartunek & Cisar (2022).

Poradie kandidátov je spojenie poradí oboch signálov. Neurónový signál sám
pridá kandidáta až od `BRAIN_NEURAL_FLOOR` (0.65). Žiadne skóre nie je
pravdepodobnosť a nič sa nezapisuje automaticky.

## Spustenie

1. Predpoklady: `C:\Supina\supina\.venv`, modely v `C:\Supina\model-cache`,
   encoder `C:\Supina\models\carp-v1\weights.safetensors`
   (SHA-256 `790eb7e2…dfdc5`). `pip install fastapi` do `.venv`.
2. Dvojklik na `START-BRAIN-API.cmd` → služba na `http://127.0.0.1:8600`.
   Kontrola: `http://127.0.0.1:8600/ready` a `/v2/capabilities`
   (`neural_enabled: true`).
3. Tailscale (raz): nainštalovať, prihlásiť sa, potom v PowerShelli:

   ```powershell
   tailscale funnel --bg 8600
   ```

   Pri prvom spustení vypíše odkaz na zapnutie HTTPS a Funnel v tailnete.
   Adresu zistíš cez `tailscale funnel status`.
4. APK: GitHub Actions → *Supina Brain pilot APK* → Run workflow, vetva
   s týmto kódom, `brain_url` = adresa z kroku 3.

Vypnutie zverejnenia: `tailscale funnel --https=443 off`.

## Bezpečnosť

- Funnel zverejní iba port 8600. Každý dopyt na `/identify` a `/enroll`
  vyžaduje platný Supabase token rybára; galériu obmedzuje RLS.
- `/health`, `/ready`, `/v2/capabilities` sú verejné a nič citlivé nevracajú.
- Do služby patrí iba publishable kľúč, nikdy service_role.
- Streamlit konzoly (8501, 8502) nezverejňuj – nemajú prihlásenie.
