# Brain v2 staging release gates

Verified in CI: Docker startup, offline model warmup, local readiness, HTTP identification with simulated backend and three Melops images (run 47825707393). Two cases are exact reference images; only one is a distinct recapture. CPU 2, memory ceiling 4 GiB. First request 28.89 s; subsequent requests 9.607 and 9.635 s. These are not production latency guarantees.

## Before external pilot

- Provision a separate HTTPS staging endpoint and staging Supabase project. Do not copy production secrets or private photos without permission.
- Verify two distinct test accounts: owner and unrelated account, private storage denial, catch visibility, expired token, cache-hit authorization. Record actual results.
- Test full photographs of carp, both anatomical sides, uncertain orientation, no fish, multiple fish, poor light and blur.
- Check maximum gallery size, cold cache, simultaneous users, memory and disk usage. Set proxy request-body cap and request timeouts; do not treat timeout as new fish.
- Keep automatic identity writes disabled. Show candidate scores as evidence, not probabilities.
- Verify manual catch creation, manual identity choice, enrollment after persistence and failure recovery.
- Confirm data retention/deletion procedures and consent before any training on user photos.
- Record immutable deployment revision and rollback image. Do not apply experimental memory migrations for the first pilot.
- Review actual results before enabling the feature in Flutter.

Independent Melops cohort (run 47820890717): full geometry 81.95% top-1, 4/67 unknown queries incorrectly accepted; combined 81.20%, 7/67. No automatic decision policy approved. These results do not establish carp field performance.
