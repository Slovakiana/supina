"""Mozog doma: príjem, rozmýšľanie, rozhodnutia, učenie a schválenie.

Vyrezanie ryby (OWLv2 + SAM 2) je v testoch nahradené: „fotka“ je už
zarovnaná syntetická ryba s náhodným vzorom šupín.
"""

import cv2
import numpy as np
import pytest

from supina_brain import segment
from supina_home import neural
from supina_home.base import register
from supina_home.ingest import ingest_inbox
from supina_home.learn import activate, learn
from supina_home.store import Home
from supina_home.think import components, decide, proposals, think

W, H = 1200, 480


def fish_pattern(seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    img = np.full((H, W), 90, np.uint8)
    for _ in range(900):
        x, y = int(rng.integers(0, W)), int(rng.integers(0, H))
        a, b = int(rng.integers(8, 22)), int(rng.integers(6, 16))
        cv2.ellipse(img, (x, y), (a, b), float(rng.uniform(0, 180)), 0, 360,
                    int(rng.integers(40, 230)), -1)
    img = cv2.GaussianBlur(img, (3, 3), 0)
    return cv2.cvtColor(img, cv2.COLOR_GRAY2BGR)


def mask() -> np.ndarray:
    m = np.zeros((H, W), np.uint8)
    cv2.ellipse(m, (W // 2, H // 2), (W // 2 - 5, H // 2 - 5), 0, 0, 360, 255, -1)
    return m


def photo(seed: int, shot: int) -> np.ndarray:
    """Tá istá ryba (seed) odfotená inak (shot): posun, natočenie, svetlo."""
    img = fish_pattern(seed)
    rng = np.random.default_rng(1000 + shot)
    m = cv2.getRotationMatrix2D((W / 2, H / 2), float(rng.uniform(-3, 3)), float(rng.uniform(0.95, 1.05)))
    m[:, 2] += rng.uniform(-10, 10, 2)
    img = cv2.warpAffine(img, m, (W, H), borderMode=cv2.BORDER_REFLECT)
    return cv2.convertScaleAbs(img, alpha=float(rng.uniform(0.85, 1.15)), beta=float(rng.uniform(-10, 10)))


@pytest.fixture
def home(tmp_path, monkeypatch):
    h = Home(tmp_path / "mozog")

    def fake_cut(bgr, head_right=None):
        return segment.FishCut(bgr, mask(), (0, 0, W, H), 0.9, 0.0, False, False)

    monkeypatch.setattr(segment, "cut", fake_cut)
    # Ryby 1..6; ryba 1 a 2 chytené dvakrát.
    shots = [(1, 0), (1, 1), (2, 0), (2, 1), (3, 0), (4, 0), (5, 0), (6, 0), (7, 0)]
    for k, (seed, shot) in enumerate(shots):
        cv2.imwrite(str(h.inbox / f"u{k:02d}_ryba{seed}.png"), photo(seed, shot))
    return h


def test_empty_start_then_proposals_and_groups(home):
    assert think(home)["catches"] == 0  # prázdna pamäť nevadí
    res = ingest_inbox(home)
    assert sum(r["status"] == "ok" for r in res) == 9
    assert ingest_inbox(home) == []  # tie isté súbory sa druhýkrát nespracujú
    r = think(home)
    assert r["catches"] == 9
    props = proposals(home)
    pairs = {(p["a"], p["b"]) for p in props if p["level"] == "silna"}
    assert (1, 2) in pairs and (3, 4) in pairs  # tá istá ryba
    assert pairs <= {(1, 2), (3, 4)}  # žiadna cudzia ryba ako silný návrh
    decide(home, 1, 2, "same")
    decide(home, 3, 4, "same")
    decide(home, 2, 5, "different")
    assert sorted(map(sorted, components(home))) == [[1, 2], [3, 4]]
    assert proposals(home) == []  # potvrdené páry už nenavrhuje
    a, b = home.catch(1)["fish"], home.catch(3)["fish"]
    assert a and b and a != b


def test_rejects_photo_without_detail(home, monkeypatch):
    cv2.imwrite(str(home.inbox / "prazdna.png"), np.full((H, W, 3), 120, np.uint8))
    res = {r["file"].split("/")[-1].split("\\")[-1]: r for r in ingest_inbox(home)}
    assert res["prazdna.png"]["status"] == "rejected"
    assert "Málo detailov" in res["prazdna.png"]["reason"]


def test_neural_embed_learn_and_manual_activation(home):
    import torch
    torch.manual_seed(0)
    path = home.models / "zaklad-test.safetensors"
    sha = neural.save(neural.CarpEncoder(), path)
    register(home, path, sha, "zaklad", None, {"test": {}}, activate=True)
    assert home.active_model()["sha"] == sha
    model = neural.load(path)
    ingest_inbox(home, model, sha)
    with home.db() as c:
        assert c.execute("SELECT COUNT(*) FROM embeddings WHERE model=?", (sha,)).fetchone()[0] == 9
    r = think(home)
    assert r["catches"] == 9
    with home.db() as c:
        assert c.execute("SELECT COUNT(*) FROM pairs WHERE sim IS NOT NULL").fetchone()[0] == 36
    for a, b in ((1, 2), (3, 4)):
        decide(home, a, b, "same")
    out = learn(home, steps=4, progress=None)
    cand = home.model(out["sha"])
    assert cand["status"] == "candidate"  # nikdy sa nenasadí sám
    assert home.active_model()["sha"] == sha
    assert "field_new" in out and "recommend" in out
    # Pokazený súbor sa nenasadí.
    (home.models / cand["file"]).write_bytes(b"pokazene")
    with pytest.raises(ValueError):
        activate(home, out["sha"], progress=lambda t: None)
    assert home.active_model()["sha"] == sha


def test_similarity_matrix_matches_pairwise():
    rng = np.random.default_rng(1)
    vecs = [rng.normal(size=(neural.ROWS * neural.COLS, neural.DIM)).astype(np.float32) for _ in range(5)]
    vecs = [v / np.linalg.norm(v, axis=1, keepdims=True) for v in vecs]
    m = neural.similarity_matrix(vecs)
    for i in range(5):
        for j in range(5):
            if i != j:
                assert abs(m[i, j] - neural.similarity(vecs[i], vecs[j])) < 1e-5
        row = neural.similarity_row(vecs[i], np.stack(vecs))
        assert abs(row[(i + 1) % 5] - m[i, (i + 1) % 5]) < 1e-5


def test_learns_from_strong_geometry_but_human_wins(home):
    from supina_home.learn import _field, auto_labels
    ingest_inbox(home)
    think(home)  # silné páry (1,2) a (3,4) bez kliknutia
    rows, _, holdout = _field(home)
    base = [("c", c["id"]) for c in rows]
    labels, used = auto_labels(home, rows, base, holdout)
    pos = {c["id"]: i for i, c in enumerate(rows)}
    assert used == 2
    assert labels[pos[1]] == labels[pos[2]] and labels[pos[3]] == labels[pos[4]]
    assert labels[pos[1]] != labels[pos[3]]
    assert all(home.catch(i)["fish"] is None for i in (1, 2, 3, 4))  # nič sa nezapísalo
    decide(home, 1, 2, "different")  # človek povedal inak → neučí sa to
    labels, _ = auto_labels(home, rows, base, holdout)
    assert labels[pos[1]] != labels[pos[2]]


def test_presentation_files_from_real_data(home, tmp_path):
    """Prezentácia: dáta, náhľady a strana vzniknú z pamäte mozgu, nič vymyslené."""
    import json

    from supina_home import present

    ingest_inbox(home)
    think(home)
    decide(home, 1, 2, "same")
    out = tmp_path / "static"
    present.build(home, out)
    show = json.loads((out / "show.json").read_text(encoding="utf-8"))
    brain = json.loads((out / "brain.json").read_text(encoding="utf-8"))
    assert len(brain["nodes"]) == 9
    assert [f["catches"] for f in show["fish"]] == [[1, 2]]
    assert (out / show["fish"][0]["img"]).exists()  # zhodné šupiny ako dôkaz
    assert {(p["a"], p["b"]) for p in show["proposals"]} == {(3, 4)}  # čaká na človeka
    assert show["latest"]["id"] == 9 and (out / show["latest"]["vision"]).exists()
    assert sum(map(sum, show["hist"].values())) == show["pairs"] == 36
    page = (out / "zive.html").read_text(encoding="utf-8")
    assert "show.json" in page and "brain.json" in page and "__BRAIN__" not in page


def test_old_memory_gets_deep_column(tmp_path):
    import sqlite3
    root = tmp_path / "stara"
    root.mkdir()
    c = sqlite3.connect(root / "mozog.sqlite")
    c.execute("CREATE TABLE pairs(a INTEGER NOT NULL, b INTEGER NOT NULL, geo INTEGER, sim REAL, "
              "model TEXT, level TEXT NOT NULL DEFAULT 'nic', verdict TEXT, decided TEXT, "
              "computed TEXT, PRIMARY KEY(a, b))")
    c.execute("INSERT INTO pairs(a,b,geo,verdict) VALUES(1,2,30,'same')")
    c.commit(); c.close()
    h = Home(root)
    with h.db() as c:
        r = dict(c.execute("SELECT * FROM pairs").fetchone())
    assert r["deep"] is None and r["verdict"] == "same" and r["geo"] == 30  # nič sa nestratilo


def test_second_eyes_same_fish_vs_other():
    from supina_home import deep
    if not deep.ready():
        pytest.skip("druhé oči nie sú nainštalované")
    e = deep.eyes()
    a, b, c = (e.features(photo(s, k), mask()) for s, k in ((1, 0), (1, 1), (3, 0)))
    same, other = deep.score(a, b), deep.score(a, c)
    assert same >= 60 and other < 20, (same, other)
    blob = deep.unpack(deep.pack(a))
    assert deep.score(blob, b) >= 60  # uloženie do pamäte nič nepokazí
