# Community Cloud API pilot

Local custom route verified with Streamlit 1.68.0 in CI run 47830009549.
Existing deployment brain.streamlit.app uses brain/lab/app.py. To test custom routes on Community Cloud, use brain/lab/api_probe.py as entrypoint on branch brain-lab-v1. Prefer a separate temporary free test app if available; otherwise preserve the existing deployment settings for rollback. Do not delete the existing app merely to test routing.

Verify GET https://brain.streamlit.app/api/health (or the temporary app hostname) returns HTTP 200 and JSON {"ok":true,"service":"supina-streamlit-probe","identification_enabled":false}, not the Streamlit HTML shell or login page. Check visual UI loads as well. If the cloud rejects the wrapper, revert entrypoint to brain/lab/app.py.

This probe does not load segmentation models, accept images or expose private data. Cloud resource limits, sleep behavior, auth forwarding and actual model runtime remain unverified. No paid infrastructure required for the probe.

## Confirmed Community Cloud routing (2026-12-07)
Owner verified in Safari that https://supina-brain-api.streamlit.app/~/+/api/health returns the expected probe JSON. The root UI also loads. Unprefixed custom paths showed the UI instead. Use /~/+/ as the public route prefix. This confirms GET routing, not authenticated POST, model memory capacity, or production readiness. Identification remains disabled pending those tests.

Cloud diagnostics revision: GET /~/+/api/capabilities and POST /~/+/api/diagnostic (empty body). Synthetic geometry only; no auth token or photos needed. Identification remains disabled. No full photo model dependencies added to the shared lab environment.
