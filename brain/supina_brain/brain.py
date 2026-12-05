"""Mozog: galéria známych rýb, hľadanie, rozhodnutie a učenie.

Identita ryby = množina všetkých jej potvrdených fotiek (odtlačkov).
Čím viac úlovkov, tým viac pohľadov na tú istú rybu a tým istejšia zhoda,
aj keď ryba rastie, starne alebo príde o šupinu.
"""

from __future__ import annotations

import math
import pickle
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

from .features import Features
from .verify import inliers
from .vocab import Vocabulary


@dataclass
class Record:
    fish_id: str
    photo_id: str
    feats: Features
    vlad: np.ndarray | None = None


@dataclass
class Candidate:
    fish_id: str
    score: int  # počet geometricky overených bodov
    photo_id: str  # fotka, s ktorou sa zhodla najlepšie
    confidence: float  # 0–1, kalibrovaná pravdepodobnosť zhody


@dataclass
class Decision:
    candidates: list[Candidate] = field(default_factory=list)
    is_new: bool = True  # žiadna známa ryba nie je dosť podobná

    @property
    def best(self) -> Candidate | None:
        return self.candidates[0] if self.candidates else None


class Brain:
    def __init__(self, vocab: Vocabulary | None = None, *,
                 shortlist: int = 25, threshold: float = 30.0,
                 slope: float = 0.25):
        self.vocab = vocab
        self.records: list[Record] = []
        # Koľko fotiek z galérie sa overí geometricky (zvyšok odfiltruje VLAD).
        self.shortlist = shortlist
        # Kalibrácia: skóre na prahu = 50 % istota, slope = strmosť krivky.
        self.threshold = threshold
        self.slope = slope

    # --- učenie -----------------------------------------------------------

    def add(self, fish_id: str, feats: Features, photo_id: str = "") -> None:
        """Pridá potvrdenú fotku k rybe (nová ryba alebo „To je ona“)."""
        vlad = self.vocab.vlad(feats.des) if self.vocab else None
        self.records.append(Record(fish_id, photo_id, feats, vlad))

    def retrain_vocab(self, k: int = 64) -> None:
        """Preučí slovník na všetkých fotkách v galérii a prepočíta VLAD."""
        self.vocab = Vocabulary.train([r.feats.des for r in self.records], k=k)
        for r in self.records:
            r.vlad = self.vocab.vlad(r.feats.des)

    def calibrate(self, genuine: list[float], impostor: list[float],
                  max_false_accept: float = 0.02) -> None:
        """Nastaví prah tak, aby cudzia ryba prešla najviac v 2 % prípadov.

        genuine: najlepšie skóre, keď ryba v galérii naozaj je.
        impostor: najlepšie skóre, keď ryba v galérii nie je (nová ryba).
        """
        imp = np.sort(np.asarray(impostor, float))
        if len(imp) == 0:
            return
        idx = min(len(imp) - 1, math.ceil((1 - max_false_accept) * len(imp)) - 1)
        self.threshold = float(imp[idx]) + 1.0
        gen = np.asarray(genuine, float)
        spread = max(1.0, float(np.median(gen)) - self.threshold) if len(gen) else 10.0
        # 50 % na prahu, ~95 % pri mediáne skutočných zhôd.
        self.slope = 3.0 / spread

    # --- rozpoznávanie ----------------------------------------------------

    def _shortlist(self, feats: Features,
                   allowed: set[str] | None = None) -> list[Record]:
        recs = [r for r in self.records
                if allowed is None or r.fish_id in allowed]
        if self.vocab is None or len(recs) <= self.shortlist:
            return recs
        q = self.vocab.vlad(feats.des)
        sims = np.array([r.vlad @ q for r in recs])
        top = np.argsort(-sims)[: self.shortlist]
        return [recs[i] for i in top]

    def confidence(self, score: float) -> float:
        return 1.0 / (1.0 + math.exp(-self.slope * (score - self.threshold)))

    def identify(self, feats: Features | list[Features], top: int = 3,
                 allowed: set[str] | None = None) -> Decision:
        """feats: odtlačok fotky (alebo viac variantov, napr. oba smery).

        allowed: obmedzenie na tieto ryby (revír, druh, bok).
        """
        variants = feats if isinstance(feats, list) else [feats]
        best: dict[str, tuple[int, str]] = {}
        for f in variants:
            for r in self._shortlist(f, allowed):
                s = inliers(f, r.feats)
                if s > best.get(r.fish_id, (-1, ""))[0]:
                    best[r.fish_id] = (s, r.photo_id)
        ranked = sorted(best.items(), key=lambda kv: -kv[1][0])[:top]
        cands = [Candidate(f, s, p, self.confidence(s)) for f, (s, p) in ranked]
        is_new = not cands or cands[0].score < self.threshold
        return Decision(cands, is_new)

    # --- uloženie ---------------------------------------------------------

    @property
    def fish_ids(self) -> set[str]:
        return {r.fish_id for r in self.records}

    def save(self, path: str | Path) -> None:
        with open(path, "wb") as f:
            pickle.dump(self, f, protocol=pickle.HIGHEST_PROTOCOL)

    @staticmethod
    def load(path: str | Path) -> "Brain":
        # Načítavaj iba súbory, ktoré vytvoril vlastný server (pickle).
        with open(path, "rb") as f:
            return pickle.load(f)
