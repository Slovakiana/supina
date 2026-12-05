"""Globálny odtlačok VLAD zo slovníka vizuálnych slov.

Slovník (k-means centrá RootSIFT popisov) sa učí z fotiek rýb. Každá
fotka sa potom zhrnie do jedného vektora, podľa ktorého sa rýchlo
vyberú kandidáti z galérie (stovky až tisíce rýb za milisekundy).
Neskôr ho môže nahradiť alebo doplniť vektor z neurónovej siete.
"""

from __future__ import annotations

import numpy as np
from sklearn.cluster import MiniBatchKMeans


class Vocabulary:
    def __init__(self, centers: np.ndarray):
        self.centers = centers.astype(np.float32)

    @property
    def k(self) -> int:
        return len(self.centers)

    @classmethod
    def train(cls, descriptors: list[np.ndarray], k: int = 64,
              sample: int = 200_000, seed: int = 0) -> "Vocabulary":
        allx = np.concatenate([d for d in descriptors if len(d)])
        rng = np.random.default_rng(seed)
        if len(allx) > sample:
            allx = allx[rng.choice(len(allx), sample, replace=False)]
        km = MiniBatchKMeans(n_clusters=k, random_state=seed, n_init=3,
                             batch_size=4096).fit(allx)
        return cls(km.cluster_centers_)

    def vlad(self, des: np.ndarray) -> np.ndarray:
        """VLAD s mocninovou a L2 normalizáciou (aj po zhlukoch)."""
        out = np.zeros((self.k, des.shape[1] if len(des) else 128),
                       np.float32)
        if len(des):
            d2 = ((des[:, None, :] - self.centers[None]) ** 2).sum(-1)
            nearest = d2.argmin(1)
            for c in range(self.k):
                m = nearest == c
                if m.any():
                    out[c] = (des[m] - self.centers[c]).sum(0)
        out = np.sign(out) * np.sqrt(np.abs(out))
        norms = np.linalg.norm(out, axis=1, keepdims=True)
        out = out / np.maximum(norms, 1e-7)
        v = out.ravel()
        return v / max(np.linalg.norm(v), 1e-7)
