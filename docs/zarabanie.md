# Zarábanie a čo merať (plán z prieskumu)

Zhrnutie z `docs/prieskum-trhu.md`. Čísla sú odhady.

## Zásady
- **Bez reklám.** Pri desiatkach tisíc rybárov nezarobia a appka by pôsobila lacno.
- **Čo bolo zadarmo, ostane zadarmo** (najväčšia sťažnosť na Fishbrain a FishAngler).
- **Nikdy nepredávať miesta ani súradnice cudzích úlovkov.**
- Predplatné sa dá zrušiť jedným ťuknutím v obchode, žiadne skryté strhávanie.

## Zadarmo navždy
Denník (aj bez signálu), feed, revíry a ich pravidlá, rebríčky, rozpoznanie ryby
(rozumný počet za mesiac), zdieľanie, export sumára.

## Šupina Pro (neskôr, keď mozog funguje naostro)
- Cena: **2,99 €/mes.** alebo **24,99 €/rok** (hlavná ponuka); prvých 500 ľudí
  doživotne za 49 €. Skúška 7–14 dní na začiatku sezóny (marec – apríl).
- Za Pro: neobmedzené rozpoznávanie, podrobná história a rast rýb, rozšírené
  štatistiky denníka (čo funguje pri akom počasí), export celej histórie.

## B2B – súkromné kaprové jazerá (najrýchlejšie peniaze)
- Katalóg rýb revíru s menami, históriou úlovkov a rastom **bez čipovania**.
- „Nevidené ryby“ (koľko sezón ich nikto nechytil) – podklad pre správcu.
- Pravidlá revíru priamo v appke, rebríček revíru ako marketing.
- Postup: 2–3 jazerá na skúšku zadarmo → potom **20–50 €/mes.** za revír.

## Čo zmerať pred spustením predplatného
| Metrika | Cieľ |
|---|---|
| Retencia D30 v sezóne | > 10 % |
| Podiel rybárov s ≥ 3 úlovkami | rastie každý mesiac |
| Chybné zhody mozgu (top‑1 nesprávne potvrdené) | < 2 % |
| Správna ryba v top‑5 na reálnych fotkách | ≥ 85 % |
| Náklad servera na 1 rozpoznanie | pod 0,01 € |
| „Fake door“ – klik na „Kúpiť Pro“ | ≥ 3–5 % aktívnych |

Presnosť mozgu ukazuje tabuľka `match_feedback` (voľby rybárov) a
`python3 -m supina_brain eval`.

## Konkurencia na sledovanie
- **Ureel (UK)** – deklaruje rozpoznanie kapra podľa šupín. Preveriť
  presnosť a veľkosť (stránka sa z nášho prostredia nedala otvoriť).
- **Fishsurfing (CZ)** – najsilnejšia sociálna sieť rybárov v CZ/SK.
- Appky zväzov (RIS ČRS 2027, SRZ 2028) – možné budúce prepojenie sumára.
