# Carp Neural V1 — verified evidence, 2026-12-07

Training: https://github.com/Slovakiana/supina/actions/runs/47839630911 (success).
Weights SHA256: 7e8958039a8c6deb20a7de328be9f805d4f1c3db44a527d4a4534f7769a9e33c.
Source: Bartunek and Cisar, Zenodo 7654255, CC BY 4.0.
30 identities, 240 controlled ROI observations, 18 train / 6 validation / 6 test identities.
429496 trainable parameters; 256-dimensional normalized embedding; trained from random initialization.
Validation top1 before training 19/36, after selection 32/36; held-out test top1 31/36.
Original simulated unknown acceptance 5/36; known correct acceptance 25/36.

Open-set experiment: https://github.com/Slovakiana/supina/actions/runs/47842148542 (success).
20 partitions of six held-out identities, 3 gallery identities each, 360 correlated known and 360 correlated unknown queries.
Similarity-only threshold 0.65 selected on validation: test known correct accept 210/360, wrong known accept 4/360, unknown accept 6/360, affected unknown identities 1/6.
Similarity + margin (0.50, 0.325): test known correct accept 217/360, wrong known accept 0/360, unknown accept 32/360, affected unknown identities 5/6.
The smaller gallery and changed protocol prevent direct comparison with the original 5/36 unknown statistic. Do not treat repeated partitions as independent observations. Neither rule is approved for deployment. No claim of field-photo accuracy or automatic identity decisions.

Memory unit checks: https://github.com/Slovakiana/supina/actions/runs/47840982284 (success).
Actual trained-weight memory reload: https://github.com/Slovakiana/supina/actions/runs/47840574517 (success). Verified SHA256, 12 reference embeddings, six held-out identities, 31/36 correct queries. Same controlled test cohort; no independent field evidence. Resumed training not yet confirmed.
Next priority: independent consented carp recapture photos with identity and capture-event labels; freeze an independent test cohort before further model selection.

## Continued training and persistent memory
Continued training run https://github.com/Slovakiana/supina/actions/runs/47842625445 succeeded. Candidate digest 790eb7e2ed3d801c88639fe37078d3588cf9e635d5289b7ea441efe84cfdfdc5. Validation 33/36 vs 32/36; reused test 33/36 vs 31/36; simulated unknown acceptance 0/36 vs 5/36; known correct acceptance 24/36 vs 25/36. Same training data, not new experience. Research only; no promotion.
Persistent pipeline https://github.com/Slovakiana/supina/actions/runs/47844503499 succeeded with parent weights, 31/36 after reopening SQLite. Manifest admission unit test https://github.com/Slovakiana/supina/actions/runs/47844926871 succeeded.
