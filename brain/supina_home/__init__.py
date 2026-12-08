"""Mozog Šupiny doma: beží na počítači majiteľa, prijíma úlovky, hľadá
rovnaké ryby a učí sa z nich.

Začína s prázdnou databázou. Každý úlovok si zapamätá (odtlačok šupín
a neurónový odtlačok), v noci porovná všetky úlovky medzi sebou a navrhne
páry „možno tá istá ryba“. Človek ich potvrdí alebo zamietne a z toho sa
mozog učí. Nový model nikdy nenasadí sám, len ho navrhne na schválenie.

Fotky ostávajú na disku majiteľa; do učenia idú iba výrezy šupín.
"""

__version__ = "0.1.0"
