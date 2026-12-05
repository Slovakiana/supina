# Šupina – pravidlá pre prácu na projekte

## Cloudflare
Na tom istom Cloudflare účte beží aj iný projekt **cotoleti**
(Workery `cotoleti` a `cotoleti-app`). Ten musí zostať nedotknutý.

- Pracuj výhradne so zdrojmi s predponou `supina-`
  (Worker `supina-api`, D1 `supina-db`, R2 `supina-photos`, Vectorize `supina-scales`).
- Nikdy nemeň, nenasadzuj, nemaž ani needituj nastavenia, tajomstvá, routy či domény
  ničoho, čo patrí projektu cotoleti alebo nemá predponu `supina-`.
- `wrangler deploy` spúšťaj iba v `backend/` s konfiguráciou, kde `name = "supina-api"`.
- Účtové nastavenia (DNS, domény, účtové pravidlá) nemeň bez výslovného súhlasu používateľa.
