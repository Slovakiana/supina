# Optional automatic fish detection
Only enable BRAIN_AUTO_SEGMENT=1 on dedicated authenticated staging server with torch,
transformers and the detector/segmenter model weights already installed and verified.
Do not enable on the free Streamlit instance. Model loading is heavyweight and the
first request can be slow. The scanner serializes automatic requests within a process.
Automatic mode accepts one fish per image, rejects uncertain orientation, masks
non-fish pixels and requires manual review. The assisted mode remains available.
No automated identity approval or training from scans.
