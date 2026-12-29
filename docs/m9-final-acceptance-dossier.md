# M9 final acceptance dossier — authoritative (PR-J + PR-K rounds)

Status: milestone/m9 @ f0d3992 (v1.0.45; docs follow-ups after
adcb29f — header/persistence note below). PR-E…PR-I corrective round
integrated at 6400825 (v1.0.43, historical section retained below).
PR-J (evidence integrity) + PR-K (final qualification + reporting)
complete, two-stage QA PASS, §9 battery complete. **STOP: no promotion
to main, no v1.1.0 preparation, no tags, no M10. Owner acceptance of
the tested SHA is required before any promotion.**

## 1. Exact revisions
| Package | Branch tip | Version | Content |
|---|---|---|---|
| PR-J bump | 9462e90 | 1.0.44 | +0.0.1 both mirrors (dedicated) |
| PR-J content | 538c0b3 | 1.0.44 | D-1/D-2/D-5/D-6/D-7 fixes + regression |
| PR-J records | 69c21c3 / 20ae839 | — | docs-only (F01+QA record; README) |
| PR-J integrated | a4576ba (record d6806e5) | 1.0.44 | merge into milestone/m9 |
| Owner-config | 2197f0e | — | 5 legacy agent deletions (owner decision, dedicated) |
| PR-K bump | 398843f | 1.0.45 | +0.0.1 both mirrors (dedicated) |
| PR-K D-3/D-4 | a9623cb + 78490aa | 1.0.45 | counting definition; dossier recomputation; fix-forward |
| PR-K records/fix | df1f0aa / 8ea60c4 | 1.0.45 | battery record; QA guard fix + P5/P6 |
| PR-K integrated | beff961 (+ adcb29f README status) | 1.0.45 | merge into milestone/m9 |

Defective base (audit): 4ef56cb (v1.0.43). main fa05147 (v1.0.18),
unchanged. Governance: intermediate +0.0.1 per PR, both mirrors,
dedicated bump commits, matching-milestone targets; check-version-bump
PASS at both pairs (manual Appendix-C equivalent; live CI not yet
demonstrated for these pairs).

## 2. PR history
PR-E…PR-I (v1.0.39–1.0.43, merged 6400825) → PR-J (v1.0.44, merged
a4576ba) → owner-config 2197f0e → PR-K (v1.0.45, merged beff961).

## 3. D-1…D-7 disposition
- **D-1** (PR-J, MEDIUM): schema-3 target-manifest binding now
  MANDATORY at load (absent/null/malformed → MANIFEST-MALFORMED),
  record-side comparison UNCONDITIONAL, generator requires
  --target-manifest. Base repro: /tmp/opencode/m9-prj-repro (false
  PASS at 4ef56cb); post-fix: /tmp/opencode/m9-prj-verify; Muse
  verified null/absent/malformed/substituted variants.
- **D-2** (PR-J, MEDIUM): frame contract — FRAME-LEN (PASS ⇒ positive
  int), FRAME-LEN-UNIFORM (one frame per run), FRAME-WIDTH (canonical
  2+Σ2w from corpus; uniformly-wrong lengths detected where
  derivable). No-corpus limitation explicit (leg L1/S5).
- **D-5** (PR-J, HIGH): expected-side hex always validated —
  HEX-ENCODING (charset + ABI width), schema-1 4-digit + oracle value
  match. "bogus"=="bogus" and 80-char hex rejected.
- **D-6** (PR-J, MEDIUM): ORACLE-EXPECTED value re-derivation from
  case_value/case_type (mod 2^(8w), two's complement) + CORPUS-*
  binding (case/type/value/expected/field against the committed
  corpus + evaluator re-derivation). Coordinated substitution caught
  only with corpus (documented limitation, pinned).
- **D-7** (PR-J, LOW): STATS-INVALID (non-negative ints, bool
  excluded; type layer rejects bool-as-int first), STATS-LIMIT
  (COMPLETE ⇒ limit; steps ≤ limit × batch_count).
- **D-3** (PR-K): ONE program-counting definition across summarize.py
  + summarize-eval.py (programs = batch_count × executed configs,
  legacy fallback 1; attempted-configs = declared; expressions =
  distinct executed cases; comparisons = total). Regression 6/6 +
  mutation proofs (hardcode, guard divergence, conflation).
- **D-4** (PR-K): external audit CONFIRMED — distinct-checks
  primary-allocation recount: conversions 250/250, pointers 200/200,
  15/15 goals (arrays surplus +24), global 2,534/2,515/2,429/2,441/
  86 (57+29). Earlier 248/250 & 196/200 conflated executed records
  with distinct checks — superseded (item 5 note). Coverage
  presentation separates shortfall from surplus (D5 leg).

## 4. Additional findings
Fixture alignment class (F05/F07/F09/F10 expected_hex widths
contradicted the ABI table — aligned to the emitter contract,
documented, intent-preserving); N10 diagnostic-layer note (bool steps
rejected via FIELD-TYPE before STATS — correct); director symlink
write-through incident (caught by D5; fix-forward 78490aa); F01
run1 director-timeout kill (accounted; run2 clean); release-gate
manifest leg blocked by owner tracked-deleted files (owner decision:
dedicated owner-config commit 2197f0e).

## 5. Root causes
Type-layer-only validation (no field-level semantics); optional
bindings silently downgrading guarantees; no oracle re-derivation of
expected values; counting definitions diverging per summarizer;
executed-records vs distinct-checks conflation in presentation.

## 6. Independent oracles / contracts
oracle.py (schema-1), evaluator.py ABI + eval_case/emit_hex (schema-2),
obs-eval.py emitter contract, tests/qual/README.md (M9.2 + PR-J),
ADR 0020, E01–E15, coverage-account.py counting policy.

## 7. Original-revision reproductions
/tmp/opencode/m9-prj-repro (repro.sh + attempt logs + B0/D*.txt at
4ef56cb); engineering-qa + Muse independent base reproductions
(/tmp/opencode/m9-prj-qa, /tmp/opencode/indqa.XF1SMd).

## 8. Permanent regressions
m9prj 24/24; prk 6/6; F01 30/30, F02 28/28, F03 14/14, F04 17/17,
F05 32/32, F06 13/13, F07 46/46, F08 7/7, F09 20/20, F10 12/12,
F11 6/6, FQA1/2 6/6, covacct 16/16, audit-family 9/9.

## 9. Mutation results
PR-J: M1/M2 (engineering-qa) + R1/R2 (Muse) detected, 0 survivors.
PR-K: P3 hardcode, D5 display, batch_count guard, conflation (M1–M4)
detected, 0 survivors. Surviving mutations: NONE recorded.

## 10. Independent QA
PR-J: engineering-qa PASS (538c0b3) + Muse PASS (69c21c3, 9 classes,
0 survivors). PR-K: engineering-qa PASS (df1f0aa, 1 LOW finding —
closed by 8ea60c4) + Muse PASS (8ea60c4, 0 survivors, READY FOR
OWNER ACCEPTANCE). Same-model peer review disclosed for engineering
stage; Muse independent stage both rounds.

## 11. Category and distinctness accounting
2,534 records / 2,515 executed / 2,429 AST-distinct / 2,441
AST+state / surplus 86 (57 cross + 29 within) / 15 goals met /
representation 5 (outside plan table) / 2 semantic-duplicate groups
disclosed (AST uniqueness is a minimum, not diversity proof).

## 12. Full 12-configuration qualification
PASS 30,180/30,180 (12 configs × 2,515; 442 s); corpus binding
VERIFIED; replay (recorded --replay-of argv verbatim) IDENTICAL
30,180 × 33 stable fields, binding VERIFIED both sides (448 s).
corpus600 default 15,090/15,090 (228 s). Random-1000 seeds
20261226/20261227: 2,000/2,000 each + replays IDENTICAL.

## 13. Replay provenance / completeness / identity
Manifest v3 (plan-derived, never observation-derived); three concepts
reported separately (structure / scope / identity); LEGACY-V1/V2
labels; corpus+oracle binding on both sides.

## 14./15. Exact counts
Batteries: as item 8 (all rc=0). M3 --all: 41 legs = 24 PASS /
17 PARTIAL / 0 FAIL (baseline match; PARTIAL = recorded-unavailable
classes, never passes); milestone-scope run 13 legs 0 FAIL.
Release gate: build-only PASS + full PASS (post owner-config).
Goldens 4/4 exact (+64-hex length). Governance PASS both pairs.
UNAVAILABLE: FQA1/2 + F09-E1 in the engineering-qa PR-J environment
(toolchain absent — honestly counted; toolchain-present runs 6/6,
20/20). No MISSING required results.

## 16. Integrity
M3 integrity CLEAN (drift-delta/contamination 0 bytes ×2 runs);
suite-run integrity discipline observed (no concurrent writers);
evidence never rewritten (D-D class: annotate, don't edit).

## 17. Runtime / resources
F01 1,596 s; F02 737 s; matrix 442 s; replay 448 s; random-1000 ~35 s
each; M3 --all 1,497 s. Evidence: artifacts/ (qual-corpus600,
qual-random, m3) + /tmp/opencode (repro/verify/qa/battery/stageC
logs) + build/qual-regression (private per-run scratch).

## 18. Limitations / owner deferrals
A1–A10, O-1, physical BBC hardware, level-R/B-Em-ROM routes never run
(py65 CPU evidence only; recorded UNAVAILABLE/PARTIAL, never passes).
No-corpus semantic binding explicitly NOT verified (labelled). Legacy
v1/v2 manifests labelled, no v3 guarantees. Null case_value: no scalar
emission (CORPUS-VALUE binds). Stale-base-on-live-PR is CI-side.

## 19. Reproduction
Progress records cite exact commands + evidence paths (docs/
progress.md v1.0.44/v1.0.45 sections; /tmp/opencode/m9-prj-verify/
verify.sh; battery logs; artifacts/m3 evidence dirs).

**Persistence note (2026-12-29, post server restart):** the
/tmp/opencode scratch cited above (repro/verify/QA/battery logs) was
wiped by the restart; it was always ephemeral and never part of the
durable record. Durable evidence is unaffected: artifacts/ (12-config
matrix 30,180 + replay IDENTICAL, random-1000 2,000 ×2 + replays,
M3 suite dirs incl. integrity), build/qual-regression workspaces,
and the in-tree permanent regressions. Re-verified green on the
integrated tree 2026-12-29 @ f0d3992: m9prj 24/24, prk 6/6,
covacct 16/16, FQA1/2 6/6, version-bump 46/46 (rc=0 each).

## 20. Recommendation
**READY FOR OWNER ACCEPTANCE** of milestone/m9 @ e0ac7dc (tested
engineering content 8ea60c4; follow-ups: 4183cc0 — README count +
cosmetic dead-assignment removal, re-verified covacct 16/16, prk 6/6,
m9prj 24/24, FQA 6/6, goldens, self-test; adcb29f/e0ac7dc — docs).
External independent audit recommended. Promotion to main (1.1.0)
requires a dedicated minor bump + explicit owner acceptance of the
tested SHA — NOT performed here.

---

## Historical: PR-E…PR-I round (v1.0.39–1.0.43, integrated 6400825)
Kept unchanged as the historical record: F09 completeness
(evidence-validate.py, regression 20/20), F10 replay provenance
(manifest v3, 12/12), F11 exit propagation (6/6), residual debt
(batching, N3P, U2b/U2c, AR157–180 → 2,429 distinct / 2,515
executed), full qualification (12-config 30,180 + replay; random-1000
2,000 + replay). QA findings D1–D4, F-QA1/2, D-A…D-D, L-1…L-3
disposed (see docs/progress.md + git history at 6400825).