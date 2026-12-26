# M9 qualification dossier — F09–F11 corrective round + residual debt (PR-E…PR-I)

Status: candidate evidence complete; **M9 acceptance WITHHELD pending
owner approval**. Independent QA was UNAVAILABLE for every package in
this round (subagent runtime rejected the Strata key: "missing or wrong
API key" — global config may not be modified to fix it). All QA gates
stay OPEN; no self-review is presented as independent QA. Promotion to
`main` (1.1.0) and any tag require explicit owner acceptance of the
tested SHA.

## 1. Revisions

- Defective base: `da3ce79` (v1.0.38, milestone/m9 tip, doc-only merge
  of PR #38 over tested candidate `7059a0c`).
- PR-E `work/m9/14-qualification-completeness` @ `dffd6ef` (v1.0.39).
- PR-F `work/m9/15-replay-provenance` @ `c9ca4bc` (v1.0.40).
- PR-G `work/m9/16-exit-propagation` @ `29bba11` (v1.0.41).
- PR-H `work/m9/17-residual-corrections` @ `44e8080` (v1.0.42).
- PR-I `work/m9/18-full-qualification` (v1.0.43) — this dossier.
- `main` @ `fa05147` (v1.0.18), protected, unchanged. No open PRs at
  the start of the round; each package branch is pushed, unmerged.

## 2. Defects corrected (F09–F11) and residual debt

### F09 — qualification completeness (PR-E)
Empty observations + empty negative-control file produced PASS 0/0;
duplicate records and duplicate NC lines produced PASS. Fix: shared
fail-closed `tests/qual/evidence-validate.py` used by both
summarizers; `summarize-eval.py` requires `--manifest`; quota stops
use partial-scope mode and stay PARTIAL. Regression
`regression-m9f09-completeness.sh` 20/20 (incl. E1: first-observation
only mutation detected end-to-end by the genuine `run-random.sh`
pilot).

### F10 — replay/batch provenance (PR-F)
Incorrect linker SHA, incorrect work identity and swapped batch
membership were accepted; all observations attributed to the first
fixture were accepted. Fix: `manifest_schema 3` with per-batch
fixture bindings and linker/target-manifest/work bindings;
`obs-eval.py` per-batch attribution; v2 manifests labelled
`LEGACY-V2` (not a complete-replay gate). Regression
`regression-m9f10-replay-provenance.sh` 12/12. Pilot + replay
VERIFIED on v3 manifests.

### F11 — exit-status propagation (PR-G)
`run-corpus600.sh` and `run-random.sh` captured the frame-comparator
exit status in `frc` and never used it (stubbed exit 127 still
returned PASS 200/200). Fix: any nonzero `frc` writes a
FRAME-CMP-FAIL build record and skips obs-eval for that config.
Systematic audit found no other captured-but-unused comparator/adapter
status. Regression `regression-m9f11-exit-propagation.sh` 6/6
(exits 1/2/3/126/127 each FAIL).

### Residual debt (PR-H)
- Random batching: `gen_random.py` used BATCH_CASES=200 while
  `gen_corpus.py` measured 120 (200 overflowed O2-flto by 890 B; 150
  overflowed O0-flto by 1,028 B). Now a single shared constant
  (`GC.BATCH_CASES`); random cases are self-contained (pure
  expressions over volatile statics, no stmts/prelude), so batching
  is purely payload-bounded. Verified: seeds 20261226/20261227 at
  count 1000 PASS 2000/2000, max payload 14,727 B; a deliberate
  single-batch (1000-case) overflow probe is rejected by the driver
  (79,491 B excess).
- N3 promote-only mutant: `cond(1,(int8_t)-1,(unsigned char)200)`
  survived the 38-case F06 set. Six discriminating cases F06-39..44
  added; the N3P mutation is now DETECTED 6/6.
- U2b/U2c vacuity: previously pinned only `rc=2`. Now require the
  generator to exist, the specific diagnostic (INPUT UNREADABLE /
  batch-union), and no output manifest written.
- D3 coverage quality: 24 genuinely distinct array cases
  (AR157–AR180: computed indices, pointer differences, casts,
  comparisons, shifts, cond-on-index) tail-appended after every
  category — existing batch boundaries and the ST049/ST050 `sn`
  window untouched. Unique AST signatures 2,405 → 2,429 (≥ 2,400);
  executed 2,491 → 2,515; append-only verified programmatically
  (0 missing, 0 changed, exactly 24 added).

## 3. Full qualification evidence (PR-I candidate)

All runs on the PR-I candidate (`run-corpus600.sh --configs`
override added; default 6 configs unchanged).

| Run | Result |
|---|---|
| corpus600 12-config matrix ({-O0,-O1,-O2,-O3,-Os,-Oz} × {-flto,-fno-lto}) | PASS 30,180/30,180, NC 7/7, v3 manifest |
| corpus600 12-config replay | IDENTICAL — 30,180 records × 33 stable fields |
| run-random pilot + replay | PASS 200/200; IDENTICAL 200 records |
| run-random count 1000 seed 20261226 + replay | PASS 2000/2000; IDENTICAL 2000 records |
| run-sweeps | PASS (checks=8, nc=3/3) |
| run-optlevels | PASS (12 configs, nc=3/3) |
| run-corpus (corpus150) | PASS 447/447 |
| run-qual-eval | PASS 174/174 |
| run-qual | PASS 18/18 |

Regression battery: 12 scripts — coverage-accounting 15/15, F01
30/30, F02 28/28, F03 14/14, F04 17/17, F05 32/32, F06 13 legs
(44 driver cases, N3P detected), F07 46/46, F08 7/7, F09 20/20,
F10 12/12, F11 6/6. (F01/F02 exceed a 600 s per-script budget while
passing every leg; F01 completed under a 2400 s budget, F02 under
1200 s — both recorded here with their budgets, not conflated.)

## 4. Counts (distinct, per evidence-integrity rule)

- PASS: 12-config matrix 30,180 comparisons; random-1000 2,000;
  pilots 200 + 174 + 447 + 18; sweeps 8 checks; optlevels 12 configs.
- FAIL: 0 in the PR-I set (all 12 regressions green, incl. F01 30/30
  under 2400 s and F02 28/28 under 1200 s).
- PARTIAL: none in the PR-I set. UNAVAILABLE: independent QA
  (all packages); physical BBC machine (owner-deferred); level-R
  routes (no physical claims).
- Replays: 30,180 + 2,000 + 200 records IDENTICAL (v3 VERIFIED).
- Corpus: 2,515 executed records, 2,429 unique AST signatures,
  2,441 canonical-unique, duplicate surplus 86 (57 cross + 29
  within) — all counted separately, never conflated.

## 5. Outstanding / residual risks

1. **Independent QA UNAVAILABLE** for PR-E…PR-I (Strata key does not
   reach the subagent runtime). Every package's QA gate is open.
   Fixing this requires a global-config change outside this round's
   authority; the director has not substituted self-review.
2. **Owner deferrals (unchanged):** A1–A10, O-1, physical BBC
   machine verification.
3. **M9 promotion** requires owner acceptance of the tested SHA;
   promotion PR (milestone/m9 → main, +0.1.0, patch zero) only on
   that acceptance. No tags. Next milestone starts from accepted main.

## 6. Recommendation

Accept the PR-I candidate as the M9 acceptance candidate **only after**
independent QA is restored and the F01/F02 long-budget rerun is
recorded; then owner acceptance of the tested SHA gates the
promotion PR. If QA cannot be restored, the owner should accept or
reject on the evidence above with the QA gap explicitly recorded.
