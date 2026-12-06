/// Texty zásad ochrany súkromia a podmienok používania.
///
/// Rovnaký text je v docs/zasady-ochrany-sukromia.md (odkaz pre Google
/// Play a App Store). Pri zmene uprav oba a zvýš [legalVersion].
library;

const legalVersion = '6. 12. 2026';

/// Odkaz pre obchody (verejná stránka s rovnakým textom).
const privacyUrl =
    'https://github.com/Slovakiana/supina/blob/main/docs/zasady-ochrany-sukromia.md';

/// Kontakt prevádzkovateľa. Pred zverejnením v obchodoch zostav appku
/// s `--dart-define=CONTACT_EMAIL=...` (alebo uprav tu).
const contactEmail = String.fromEnvironment(
  'CONTACT_EMAIL',
  defaultValue: '(kontaktný e-mail doplníme pred zverejnením)',
);

const privacySections = <(String, String)>[
  (
    'Kto spracúva tvoje údaje',
    'Appku Šupina prevádzkuje jej autor (ďalej „my“). Kontakt: '
        '$contactEmail. Údaje sú uložené v službe Supabase v dátovom centre '
        'vo Frankfurte (EÚ).',
  ),
  (
    'Aké údaje ukladáme',
    '• E-mail a heslo (heslo len zašifrované) na prihlásenie.\n'
        '• Meno alebo prezývku a profilovú fotku, ak ju pridáš.\n'
        '• Úlovky: fotku ryby, revír, druh, bok, váhu, dĺžku, poznámku, '
        'nástrahu, montáž, hĺbku, miesto (prút, vzdialenosť, dno, krmenie), '
        'starostlivosť o rybu (čas mimo vody, ošetrenie, zranenie) a počasie '
        'v čase úlovku.\n'
        '• Lajky, komentáre, nahlásenia a zoznam zablokovaných rybárov.\n'
        '• Upozornenia pre teba (kto chytil tvoju rybu, komentár, lajk).\n'
        '• Pri rozpoznávaní: čo appka navrhla a čo si vybral (na zlepšenie '
        'rozpoznávania).',
  ),
  (
    'Poloha',
    'Ak to povolíš, appka pri pridávaní úlovku zistí približnú polohu '
        '(asi na 1 km) len preto, aby sa opýtala služby Open-Meteo na '
        'počasie. Polohu neukladáme a nikomu ju neposielame okrem tohto '
        'dopytu. Miesto úlovku vidia ostatní len ako názov revíru. Pred '
        'odoslaním appka z fotky odstráni GPS súradnice a ostatné údaje o '
        'telefóne (metadáta EXIF). Ak je zapnuté rozmazanie pozadia, '
        'appka v telefóne rozmaže okolie ryby, aby nebolo poznať miesto; '
        'originál fotky ostáva len v telefóne.',
  ),
  (
    'Kto vidí tvoje úlovky',
    'Úlovky, meno, profilová fotka, lajky a komentáre sú viditeľné pre '
        'všetkých prihlásených rybárov v appke. To je podstata appky: aby '
        'bolo vidieť, kto akú rybu chytil. Fotky úlovkov sú uložené pod '
        'náhodným odkazom. Na fotke nemusí byť tvoja tvár; stačí ryba. '
        'Úlovok označený „Len pre mňa“ vidíš iba ty a nik sa oň nedozvie. '
        'Nástrahu, montáž, hĺbku a miesto (prút, vzdialenosť, krmenie) '
        'vidíš len ty, kým ich sám nezdieľaš.',
  ),
  (
    'Rozpoznávanie rýb',
    'Fotka úlovku sa porovnáva s fotkami rýb v tom istom revíri, aby '
        'appka spoznala konkrétnu rybu podľa vzoru šupín. Porovnáva sa iba '
        'ryba, nie ľudia na fotke. Tvoja voľba („To je ona“, „Nová ryba“) '
        'sa ukladá a slúži na zlepšenie rozpoznávania.',
  ),
  (
    'Komu údaje neposkytujeme',
    'Údaje nepredávame, nepoužívame na reklamu a neposielame ich tretím '
        'stranám okrem poskytovateľov, bez ktorých appka nefunguje '
        '(Supabase na ukladanie, Open-Meteo na počasie, server '
        'rozpoznávania rýb).',
  ),
  (
    'Ako dlho údaje uchovávame',
    'Kým máš účet. Úlovok môžeš kedykoľvek upraviť alebo zmazať. Účet '
        'zmažeš v Profile → Nastavenia → Zmazať účet: zmažú sa tvoje '
        'úlovky, fotky, komentáre, lajky a profil. Ryby, ktoré si pomenoval '
        'a chytili ich aj iní, zostanú s menom, ale bez odkazu na teba.',
  ),
  (
    'Tvoje práva (GDPR)',
    'Máš právo na prístup k údajom, ich opravu, vymazanie, obmedzenie '
        'spracúvania, prenosnosť a právo namietať. Napíš nám na '
        '$contactEmail. Sťažnosť môžeš podať Úradu na ochranu osobných '
        'údajov SR (dataprotection.gov.sk).',
  ),
  (
    'Deti',
    'Appka je určená pre osoby od 16 rokov. Mladší rybári ju môžu '
        'používať len so súhlasom rodiča, ktorý účet založí a spravuje.',
  ),
];

const termsSections = <(String, String)>[
  (
    'Slušnosť',
    'Zakázaný je urážlivý, vulgárny, nenávistný alebo obťažujúci obsah, '
        'spam, reklama a falošné úlovky. Na fotkách nesmú byť iné osoby '
        'bez ich súhlasu.',
  ),
  (
    'Nahlasovanie a blokovanie',
    'Nevhodný úlovok, komentár alebo rybára môžeš nahlásiť. Nahlásenia '
        'kontrolujeme do 24 hodín; nevhodný obsah odstránime a autora '
        'môžeme zablokovať. Rybára si môžeš sám zablokovať, potom jeho '
        'obsah neuvidíš.',
  ),
  (
    'Tvoj obsah',
    'Fotky a údaje, ktoré pridáš, zostávajú tvoje. Pridaním nám dávaš '
        'súhlas zobraziť ich v appke ostatným rybárom a použiť ich na '
        'rozpoznávanie rýb. Šupina Art vytvorí obraz z tvojej fotky pre '
        'tvoju osobnú potrebu.',
  ),
  (
    'Rozpoznávanie nie je neomylné',
    'Appka môže rybu zameniť. Pred potvrdením porovnaj fotky.',
  ),
  (
    'Rybárske pravidlá',
    'Appka nenahrádza rybársky lístok, povolenku ani pravidlá revíru. '
        'Dodržiavaj ich a s rybou zaobchádzaj šetrne.',
  ),
];
