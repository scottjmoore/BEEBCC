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
| 1 | Automated LANGUAGE tests (suite legs) | M3-1 DONE: m0-probes/m1-build/m2-core legs wired + VERIFIED (fix re-run Run A 9/9 + Run B 11/11 PASS; layout P01-P15 via m2-core legacy hatch); M3-3: final-run verdict lines | IN PROGRESS (M3-1) |
| 2 | Automated ABI tests (suite legs) | M3-1 DONE: bindings/osword/stack/enum/agg legs wired + VERIFIED (Run A 9/9 PASS); M3-2: files/files5c/closeout/exitbrk legs | IN PROGRESS (M3-1) |
| 3 | Automated RUNTIME tests (suite legs) | M3-2: runtime runner leg (snapshot EV handling) + filedemo dual-emulator leg | QUEUED (M3-2) |
| 4 | Automated NEGATIVE tests (suite legs) | M3-2: run-neg (m1) + neg-zp refusal + launcher refusals + BRK-map legs | QUEUED (M3-2) |
| 5 | Independent expected results (host oracles) | tests/host/ scaffold DONE (M3-1): 3/3 fixtures PASS (enum-ladder calibrated to the target ladder; packed-layout dual-computation; oswrch-stub byte-exact) — caught a real issue pre-target; M3-2/3: rt-* extension record | IN PROGRESS (M3-1) |
| 6 | Corruption checks | Suite integrity checks PROVEN (M3-1): tree-drift (156 files mtime+sha256) + contamination (find -newermt) + no-overwrite (1551-file manifest incl. the RUNTIME2 triple) — CLEAN/INTACT on every completed run; final-run record = M3-3 | IN PROGRESS (M3-1) |
| 7 | Deterministic failure replay | Per-leg replay recording DONE (M3-1, spot-checked: exact command + env + snapshot manifest + verdict lines per leg); M3-2: --replay-leg check mode; M3-3: demonstration (sample legs replayed byte-identically) | IN PROGRESS (M3-1) |
| 8 | Regression fixtures | Fixture-corpus inventory: the M0-M2 fixtures now suite-driven (leg manifest = the inventory); any NEW regression fixtures added (e.g., strncat-deviation signature as a standing assertion) recorded | QUEUED (M3-2/3) |
| 9 | Per-milestone subset runner (§8:204) | Subset-selection DEMONSTRATED (M3-1 fix re-run): --domains language,abi = exactly 9 legs; default scope = exactly 11 legs; manifest-parse guard 17/17; M3-3: final full-suite --all run | IN PROGRESS (M3-1) |
| 10 | QA#9 M3 close audit | Independent verification per PLAN §11.6 (symmetric to QA#5-#8): suite reproduction + exit-evidence traceability | QUEUED (after M3-3) |

## Close criteria

- Rows 1-9 evidenced (final full-suite run green or honest PARTIAL with
  recorded UNAVAILABLEs — §9 discipline).
- QA#9 passed (or fix-first list cleared + re-audited).
- M3+ backlog recorded: the M2 deferral-ledger items not absorbed by
  M3 (m3-plan backlog section) + anything M3 surfaces.