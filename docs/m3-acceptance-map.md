# M3 acceptance map — "Correctness" (skeleton, 2026-12-17; fill at each dispatch's processing)

Contract: PLAN.md §8:197 (M3 · Correctness — "Automated language, ABI,
runtime and negative tests") + §8:204 ("M3 consolidates tests written
from M0 onward. Run the relevant subset at every milestone.") + exit
evidence: independent expected results, corruption checks,
deterministic failure replay and regression fixtures.
Baseline: M2 CLOSED 2026-12-17 (b6c4738). Plan: docs/m3-plan.md
(design decisions resolved 2026-12-17). M3 close = acceptance-map +
progress record (no freeze ADR — M3 is not an ABI gate; QA#9 audit
per the M1/M2 precedent precedes the close record).

## Deliverable rows

| # | Deliverable | Evidence (fill per dispatch) | Status |
|---|---|---|---|
| 1 | Automated LANGUAGE tests (suite legs) | M3-1: m0/m1/layout/interop legs wired + dev-run verdicts; M3-3: final-run verdict lines | QUEUED (M3-1) |
| 2 | Automated ABI tests (suite legs) | M3-1: bindings/osword/stack/enum/agg/exitbrk/files legs wired + dev-run verdicts | QUEUED (M3-1) |
| 3 | Automated RUNTIME tests (suite legs) | M3-2: runtime runner leg (snapshot EV handling) + filedemo dual-emulator leg | QUEUED (M3-2) |
| 4 | Automated NEGATIVE tests (suite legs) | M3-2: run-neg (m1) + neg-zp refusal + launcher refusals + BRK-map legs | QUEUED (M3-2) |
| 5 | Independent expected results (host oracles) | tests/host/ scaffold (M3-1: 2-3 wired fixtures) + coverage extension record (M3-2/3): per-fixture oracle status | QUEUED (M3-1) |
| 6 | Corruption checks | Suite integrity checks proven (M3-1): tree-drift baselines + contamination (find -newermt) + no-overwrite spot-manifests — verdicts in the dev-run + final-run records | QUEUED (M3-1) |
| 7 | Deterministic failure replay | Per-leg replay-command recording (M3-1) + --replay-leg check mode (M3-2) + M3-3 demonstration: replay sample legs in fresh snapshots, verdicts diff byte-identically | QUEUED (M3-1/2/3) |
| 8 | Regression fixtures | Fixture-corpus inventory: the M0-M2 fixtures now suite-driven (leg manifest = the inventory); any NEW regression fixtures added (e.g., strncat-deviation signature as a standing assertion) recorded | QUEUED (M3-2/3) |
| 9 | Per-milestone subset runner (§8:204) | Subset-selection demonstration: --domains language,abi run (M3-1 dev evidence) + the final full-suite run (M3-3); the mechanism documented for M4+ use | QUEUED (M3-1/3) |
| 10 | QA#9 M3 close audit | Independent verification per PLAN §11.6 (symmetric to QA#5-#8): suite reproduction + exit-evidence traceability | QUEUED (after M3-3) |

## Close criteria

- Rows 1-9 evidenced (final full-suite run green or honest PARTIAL with
  recorded UNAVAILABLEs — §9 discipline).
- QA#9 passed (or fix-first list cleared + re-audited).
- M3+ backlog recorded: the M2 deferral-ledger items not absorbed by
  M3 (m3-plan backlog section) + anything M3 surfaces.