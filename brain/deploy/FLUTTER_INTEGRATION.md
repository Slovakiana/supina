# Šupina Brain – staging integration v2

Use HTTPS base URL supplied by deployment. Never embed a service role key.
Use the current authenticated Supabase user's access token as Authorization: Bearer TOKEN.

1. GET /health and GET /v2/capabilities. These are liveness and contract discovery, not proof of segmentation readiness.
2. POST /v2/identify as multipart: photo (JPEG), water_id (UUID), species (existing database species value), side (left/right). Max 15 MiB and 25 MP. Do not send an owner ID.
3. Render candidates using fish_id, catch_id and geometric_score. Score is not a probability.
4. manual_review: show possible matches, require explicit human choice. insufficient_evidence: allow retry or manual creation, never automatically assert a new identity.
5. Persist selected identity using the existing authorized catch workflow. POST /enroll with catch_id only after catch creation; this warms the fingerprint cache, not consent or identity confirmation.
6. Separate experimental memory endpoints require server configuration and staged migrations; do not invoke them as a substitute for existing catch writes.

Errors: 400 invalid image; 401 reauthenticate; 413 resize; 422 recapture/check fields; 502/503 retry with backoff. Network timeout is not a new fish. Do not replay non-idempotent catch writes automatically.

Staging acceptance: real full-photo segmentation, both sides, wrong-side rejection, RLS permissions across accounts, gallery completeness, latency and resource limits, retry and offline behavior. No production rollout or calibrated confidence until these pass.

Check GET /ready before staging smoke tests. HTTP 503 means local model/cache/config readiness is incomplete. HTTP 200 does not verify live Supabase access. Accepted input formats JPEG, PNG, WEBP. The initial gallery ceiling is 200 reference photographs; a larger gallery produces 503, not a truncated match list.

## Retry and gallery completeness

Treat incomplete_gallery as an incomplete search, not evidence of a new identity. Display gallery_requested and gallery when useful. A 503 with Retry-After: 5 indicates a busy worker; retry only the read-only identification request with bounded backoff. HTTP 422 may mean insufficient biometric detail, not absence of a fish. Do not retry catch creation automatically. Keep manual confirmation mandatory.

## Zapnutie rozpoznávania

Appka posiela fotku na /v2/identify iba vtedy, keď /v2/capabilities vráti `identification_enabled: true`. Služba v `service/app.py` ho vracia, keď má nastavený SUPABASE_URL (https) a SUPABASE_KEY; prevádzkovateľ ho vypne cez `BRAIN_IDENTIFY_ENABLED=0`. Streamlit sonda (`lab/api_probe.py`) rozpoznávanie nerobí a vracia `false`, takže APK nasmerovaná na ňu vždy ponúkne ručný výber.

Galéria sa sťahuje z verejnej adresy fotky (`/object/public/`). Ktoré úlovky do nej patria, určuje databáza (RLS na `catches`, súkromné úlovky iných rybárov tam nie sú). Cez `/object/authenticated/` by Storage pustil iba vlastné fotky rybára.
