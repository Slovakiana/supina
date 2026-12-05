# Šupina

Rybárska appka pre Android a iOS: rybár odfotí úlovok a appka podľa šupín
rozpozná **konkrétnu rybu**. Ukáže, kto ju kedy chytil a v akých mierach.
Kto ju chytí ako prvý, môže ju pomenovať. Funguje pre súkromné revíry aj zväzové vody.

## Štruktúra

- `app/`: Flutter aplikácia (Android + iOS)
- `backend/`: Cloudflare (Workers + D1 + R2 + Vectorize), zatiaľ návrh schémy

## Stav

- [x] Kostra appky: prihlásenie menom, feed úlovkov, revíry, profil ryby,
      pridanie úlovku s fotkou, potvrdenie zhody a pomenovanie novej ryby
- [ ] Backend na Cloudflare (API, databáza, fotky)
- [ ] Skutočné rozpoznávanie podľa šupín. Teraz ide o **demo s náhodnou zhodou**.
- [ ] Skutočné prihlásenie (e-mail / Google / Apple)

## Vývoj

```bash
cd app
flutter test
flutter build apk --release
```

iOS build (`flutter build ios`) treba spustiť na Macu s Xcode.
