# Šupina Brain Console

The default `brain/lab/app.py` is now the read-only console. `legacy_lab.py` preserves the old lab; it can still be run separately with `streamlit run brain/lab/legacy_lab.py`. `api_probe.py` keeps its existing API routes and disabled identification flag.

The console reads public GitHub Actions run and step metadata for the allowlisted neural workflows on `brain-lab-v1`. It shows actual source timestamps in Europe/Bratislava, active steps, completed runs, errors and stale data. It does not expose raw job logs or fabricate neuron activity. Detailed stdout/epochs are linked directly to GitHub Actions.

Anonymous polling: 360 seconds (public API rate limit). Optional server-side `GITHUB_READ_TOKEN` Streamlit secret or environment variable, scoped read-only to public repo Actions: 30 seconds. Never paste tokens into chat, commit them or display them in the browser. Do not make the repository private without adding authentication to this public console; the console is designed for public workflow metadata only.

Current coverage: latest 50 branch runs, displayed history up to 16 relevant runs, detailed steps for up to 3 active and 1 latest completed run. Not a real-time stdout stream or inference telemetry. No production writes or changes to the mobile app.

Streamlit Cloud should pick up the branch commit when linked to this entrypoint; actual deployed UI must be checked separately.
