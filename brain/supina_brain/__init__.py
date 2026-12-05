"""Šupina Brain – rozpoznávanie konkrétnej ryby podľa vzoru šupín.

Postup (podrobne v docs/mozog-architektura.md):

1. Príprava: výrez boku ryby (hlava vpravo), odstránenie hlavy a chvosta,
   vyrovnanie jasu (CLAHE).
2. Odtlačok: lokálne príznaky RootSIFT (body na hranách šupín) +
   globálny vektor VLAD naučený zo slovníka vizuálnych slov.
3. Hľadanie: VLAD vyberie najpodobnejších kandidátov z galérie revíru,
   potom sa každý overí geometricky (MAGSAC) – zhodné body musia
   sedieť v rovnakom usporiadaní.
4. Rozhodnutie: skóre → pravdepodobnosť zhody; pod prahom „nová ryba“.
5. Učenie: každý potvrdený úlovok („To je ona“) sa pridá do galérie
   ryby, slovník a prahy sa pravidelne preučia na nových dátach.
"""

from .brain import Brain, Candidate, Decision

__all__ = ["Brain", "Candidate", "Decision"]
__version__ = "0.2.0"
