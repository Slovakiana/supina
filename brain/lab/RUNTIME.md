# Šupina Brain — local research runtime
This is a runnable operator-driven brain, not only a benchmark. It uses the approved research encoder from run 47842625445, digest 790eb7e2ed3d801c88639fe37078d3588cf9e635d5289b7ea441efe84cfdfdc5. The rejected EvidenceNet remains experimental; the runtime uses the more conservative cosine policy.

From repository root on a computer with Python 3.12 and GitHub CLI:
```sh
git checkout brain-lab-v1
python -m venv .venv
. .venv/bin/activate
pip install torch --index-url https://download.pytorch.org/whl/cpu
pip install -r brain/lab/requirements.txt safetensors
gh run download 47842625445 -R Slovakiana/supina -n carp-neural-continued-v1 -D encoder
python brain/lab/brain_runtime.py --weights encoder status
streamlit run brain/lab/brain_operator.py --server.address 127.0.0.1 --server.maxUploadSize 15
```
The local operator UI runs at http://127.0.0.1:8501. Do not deploy it publicly: it has no authentication. It receives aligned ROI crops (not full catch photos), analyzes neural embeddings, asks for a second region, and proposes candidates for explicit human review. Human-confirmed references are stored locally in SQLite; raw image files are not retained by this runtime. No production data writes.

CLI examples:
```sh
python brain/lab/brain_runtime.py --weights encoder observe catch-001 left ROI1 path/to/roi1.png
python brain/lab/brain_runtime.py --weights encoder observe catch-001 left ROI2 path/to/roi2.png
python brain/lab/brain_runtime.py --weights encoder confirm catch-001 carp-001 --evidence tag-record-reference
python brain/lab/brain_runtime.py --weights encoder events
```
Only confirm identities with actual independent evidence. For a three-identity gallery with one reference per region per fish, the conservative two-region policy can propose a match. Other gallery configurations remain manual-review only. No calibrated probabilities.

## Learning process
Launch a second local terminal:
```sh
python brain/lab/brain_cycle.py --weights encoder --watch
```
This process scans local brain-state/inbox/ every 30 seconds. Each bundle is a directory containing manifest.json, audit.json and images/. It claims a new audit-bound manifest once, trains a candidate with old-data replay, checks validation and new test data, retains the current encoder, and records real epoch and outcome events to the same SQLite journal. The operator console refreshes its journal every 2 seconds. Without a valid new bundle it remains idle.

Manifest row format is defined by carp_training_manifest.py plus region (ROI1/ROI2). All rows need species Cyprinus carpio, identity, side, region, capture_event, observation, file, sha256, split (train/validation/test), identity_verified=true, training_allowed=true, verification_reference and permission_reference. Require one aligned anatomical side, at least six identities per disjoint split and both regions from at least two separate capture events per identity. File paths relative to images/. Human review must confirm identities are also distinct from the original dataset, consent and provenance; the machine cannot establish that fact. Audit file contains approved=true, manifest_sha256 (actual digest of manifest bytes), review_reference (real audit reference). Do not use fabricated approval or include secrets. Interrupted jobs require operator review; they are not retried automatically.

The current learning worker always trains against the verified initial parent and saves a candidate separately if it passes the bounded research checks. Automatic replacement, multi-generation training from an accepted new parent, and re-embedding the existing memory from consented source images remain unimplemented. Raw photos must be retained separately with permission for future re-embedding. Current artifacts expire; download and back them up. No live field validation, general reasoning, consciousness, public inference server, or automatic identity writing.
