# Šupina cognitive research system
Branch brain-lab-v1; research only. No app, production or credential changes.

## Verified baseline
Encoder candidate from run 47842625445, SHA256 790eb7e2ed3d801c88639fe37078d3588cf9e635d5289b7ea441efe84cfdfdc5.
Persistent integration and open-set run 47846238841 succeeded: 33/36 closed-set queries, 240/360 correct known proposals, 0/360 incorrect known, 0/360 unknown accepted using validation threshold .575. Repeated partitions of six held-out fish, not 360 independent identities.
Rule-based cognitive controller unit checks: run 47846892443 succeeded. Not learned reasoning.

## New experiments
- Learned evidence network: run 47847468385. Trains a second neural network on six features from two region score vectors. Compares active second-region acquisition against an equal-protocol cosine baseline. Validation-only thresholds, test report includes wrong-known and unknown acceptance, second-region request rate. Ranking learned; action selection remains bounded rules.
- Continual learning: run 47847616192. Train initial encoder from scratch on 12 fish; reveal six previously excluded train identities; compare new-only and balanced old/new replay, equal steps and batches; evaluate fourth session and separate validation/test identities. Not production learning.
- Cognitive agent integration: workflow supina-cognitive-agent.yml. Load both weight files, validate version binding, persist gallery, request second ROI if needed, verify against offline result. Exactly three gallery identities; no automatic identity writes.

## Acceptance criteria
1. All three experiments actually complete with artifacts, digests and reproducible reports.
2. Learned scorer must demonstrate benefit over cosine baseline without trading away unacceptable unknown/wrong-known acceptance. Compare only under same protocol. No automatic promotion.
3. Incremental learning must show measurable gain on new identities with documented old-identity retention; failure or regression is reportable, not hidden.
4. Integration must reproduce evaluation and reject unsupported gallery size or mismatched model version.
5. Before real-use claims: consented independent carp field-photo cohort with capture-event separation, left/right and aligned anatomical regions, open-set unknown identities, independent identity-level uncertainty estimates. No accuracy guarantee from controlled data.
6. Before autonomous learning: audited data admission, trainer, candidate validation, model/version migration and rollback; activation remains explicit and controlled.

This is a specialized experimental agent with learned visual and hypothesis scores plus a hand-coded action policy. No consciousness, general intelligence, self-directed goals or unconstrained reasoning is established. Workflow artifacts currently expire after 30 days; archive approved weights before expiry. Model versions must never mix embeddings.
