# Staging deployment – first pilot (v2)
Use an isolated staging Supabase project with the existing catch/fish schema, RLS and private catch-photos bucket. No production changes. Do not apply experimental memory migrations for this pilot. Keep BRAIN_MEMORY_ENABLED=0 and BRAIN_MEMORY_WRITES_ENABLED=0; leave service-role key unset.

## Host preparation
Provision a Docker host with adequate disk space, at least 2 CPU for the brain, 4 GiB brain memory plus gateway and operating system headroom. Point a staging DNS hostname at that host; permit inbound 80/443, restrict SSH, never expose 8080 publicly.

From brain/deploy, create a private .env outside Git with SUPABASE_URL, SUPABASE_KEY (staging publishable key) and BRAIN_DOMAIN (hostname only). Use chmod 600. Run:
```sh
docker compose -f compose.yaml -f compose.https.yaml config --quiet
docker compose -f compose.yaml -f compose.https.yaml up -d --build
docker compose -f compose.yaml -f compose.https.yaml ps
```
Check https://HOST/health, /ready and /v2/capabilities. Confirm automatic_identity_write is false, memory flags false, and /identify, /docs and /v1/memory/identities return 404 via the gateway. Local readiness is not proof of backend access.

Run RELEASE_CHECKLIST.md and FLUTTER_INTEGRATION.md with two authorized staging accounts and licensed or consented carp images. Never pass tokens via URL or log them. Set client timeout based on measured pilot latency; 180 s proxy header timeout is a ceiling, not an SLA. Do not retry catch creation automatically.

Record Git commit, image ID, test results and previous known-good image before rollout. Rollback by restoring the previous tested image/configuration; do not delete the private data volume as part of rollback. Experimental memory migrations require a separate reviewed procedure and explicit approval.
