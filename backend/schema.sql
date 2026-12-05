-- Návrh schémy databázy Cloudflare D1 pre Šupinu.
-- Fotky budú v R2, „odtlačky“ šupín (vektory) vo Vectorize s metadátami
-- water_id, species a side, aby sa porovnávalo len v rámci revíru.

CREATE TABLE anglers (
  id          TEXT PRIMARY KEY,
  name        TEXT NOT NULL,
  created_at  TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE waters (
  id          TEXT PRIMARY KEY,
  name        TEXT NOT NULL,
  type        TEXT NOT NULL CHECK (type IN ('private', 'union')),
  location    TEXT,
  owner_id    TEXT REFERENCES anglers(id)   -- správca súkromného revíru
);

CREATE TABLE fish (
  id          TEXT PRIMARY KEY,
  water_id    TEXT NOT NULL REFERENCES waters(id),
  species     TEXT NOT NULL,
  name        TEXT NOT NULL,
  named_by    TEXT NOT NULL REFERENCES anglers(id),
  created_at  TEXT NOT NULL DEFAULT (datetime('now'))
);
CREATE INDEX fish_water ON fish(water_id, species);

CREATE TABLE catches (
  id          TEXT PRIMARY KEY,
  fish_id     TEXT NOT NULL REFERENCES fish(id),
  angler_id   TEXT NOT NULL REFERENCES anglers(id),
  water_id    TEXT NOT NULL REFERENCES waters(id),
  caught_at   TEXT NOT NULL,
  side        TEXT NOT NULL CHECK (side IN ('left', 'right')),
  weight_kg   REAL,
  length_cm   REAL,
  photo_key   TEXT,            -- kľúč fotky v R2
  note        TEXT,
  confirmed   INTEGER NOT NULL DEFAULT 1  -- rybár potvrdil zhodu
);
CREATE INDEX catches_fish ON catches(fish_id, caught_at);
CREATE INDEX catches_angler ON catches(angler_id, caught_at);
