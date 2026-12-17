# M3 acceptance map — "Correctness" (CLOSED 2026-12-17 — QA#9 PASS; rows filled per dispatch)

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
| 1 | Automated LANGUAGE tests (suite legs) | M3-1 DONE: m0-probes/m1-build/m2-core legs wired + VERIFIED (fix re-run Run A 9/9 + Run B 11/11 PASS; layout P01-P15 via m2-core legacy hatch); M3-3 FINAL: m0-probes/m1-build/m2-core legs PASS (m3-suite-20261217-094017/verdicts/) | CLOSED (QA#9 PASS — verified at ca632a0, 2026-12-17) |
| 2 | Automated ABI tests (suite legs) | M3-1 DONE: bindings/osword/stack/enum/agg legs wired + VERIFIED (Run A 9/9 PASS); M3-2: files/files5c/closeout/exitbrk legs; M3-3 FINAL: bindings/osword/stack/enum/agg + files5c/closeout PASS, files/exitbrk PARTIAL recorded (final-run verdicts/) | CLOSED (QA#9 PASS — verified at ca632a0, 2026-12-17) |
| 3 | Automated RUNTIME tests (suite legs) | M3-2 DONE (dev-verified): m2-runtime leg PASS (085110, 774s, sections I-VII, beebjit+B-Em exercised — snapshot AUD-safe); M3-3 FINAL: m2-runtime PASS 782.8s sections I-VII, beebjit+B-Em both exercised (snapshot AUD-safe; RUNTIME2 triple untouched, hash-verified) | CLOSED (QA#9 PASS — verified at ca632a0, 2026-12-17) |
| 4 | Automated NEGATIVE tests (suite legs) | M3-2 DONE (dev-verified): m1-neg (neg-zp refusal section A) + launcher refusals (BIG/MID/MIS + B-Em) legs PASS; M3-3 FINAL: m1-neg PASS + launcher PASS (refusals BIG/MID/MIS) + m2-files PARTIAL (discrepancy signature verbatim, recorded NOT a pass) + m2-exitbrk PARTIAL (P5-(a) injection UNAVAILABLE — measured ceiling, recorded NOT a pass) | CLOSED (QA#9 PASS — verified at ca632a0, 2026-12-17) |
| 5 | Independent expected results (host oracles) | tests/host/ scaffold DONE (M3-1): 3/3 fixtures PASS (enum-ladder calibrated to the target ladder; packed-layout dual-computation; oswrch-stub byte-exact) — caught a real issue pre-target; M3-2: rt-* extension 6/6 byte-exact; M3-3 FINAL: host-oracles leg PASS 6/6 + durable copy artifacts/m3/m3-final-run-host-oracle-summary-20261217.txt | CLOSED (QA#9 PASS — verified at ca632a0, 2026-12-17) |
| 6 | Corruption checks | Suite integrity checks PROVEN (M3-1): tree-drift (156 files mtime+sha256) + contamination (find -newermt) + no-overwrite (1551-file manifest incl. the RUNTIME2 triple) — CLEAN/INTACT on every completed run; M3-3 FINAL: CLEAN / INTACT(1551 Δ0, RUNTIME2 triple hash-verified 75e3ed16/764adad5/ac75687a) / CLEAN (EV/integrity/*) | CLOSED (QA#9 PASS — verified at ca632a0, 2026-12-17) |
| 7 | Deterministic failure replay | Per-leg replay recording (M3-1) + --replay-leg check mode IMPLEMENTED + 8 demos (M3-2: 5 byte-identical PASS incl. cross-HEAD determinism + PARTIAL-leg check; 3 DRIFT exit 1 kept — incl. the m2-files pre/post-fix semantic-change demo proving the contract notices classification changes); M3-3 FINAL: 3 demos FROM the final-run's records byte-identical exit 0 (m1-manifest/m2-stack/m2-agg — verdict-diff 0 B; cross-HEAD determinism @ e6e55ed recorded not gating) + 17 replay records | CLOSED (QA#9 PASS — verified at ca632a0, 2026-12-17) |
| 8 | Regression fixtures | Fixture-corpus inventory = the 17-leg manifest; oracle coverage 6/6 byte-exact (enum-ladder, packed-layout, oswrch-stub, rt-mem 98B, rt-str 158B, rt-fmt 40B — read-only stubs, no mirror drift; rt-printf/rt-wide deferred with documented reasons; strncat DEV target-only, host oracle pins STRNCAT-OK — neither asserted nor hidden); M3-3 FINAL: manifest sha recorded in the run's snapshot-manifest.txt; oracle records durable-copied into artifacts/m3/ | CLOSED (QA#9 PASS — verified at ca632a0, 2026-12-17) |
| 9 | Per-milestone subset runner (§8:204) | Subset-selection DEMONSTRATED (M3-1 fix re-run): --domains language,abi = exactly 9 legs; default scope = exactly 11 legs; manifest-parse guard 17/17; M3-3 FINAL: --all run 17/17 parsed + executed, guard complete; M4+ usage doc committed (tests/m3/README.md, 1caf8e3) | CLOSED (QA#9 PASS — verified at ca632a0, 2026-12-17) |
| 10 | QA#9 M3 close audit | Independent verification per PLAN §11.6 (symmetric to QA#5-#8): suite reproduction + exit-evidence traceability; handoff package = M3-3 report Part 5 (10-item index); brief: /tmp/opencode/beebcc-check/qa9-brief.md (finalized 2026-12-17); QA evidence: /tmp/opencode/beebcc-check/qa9-dev/ (3 fresh replays + full 1551-file re-hash + 4 negative probes — director-verified on disk) | DONE — QA#9 PASS, recommendation CLOSE (4/4 checks, 0 [P] findings, 4 INFO; report /tmp/opencode/beebcc-check/qa9-report.txt, 18,780 B) |

## Close criteria

- Rows 1-9 evidenced (final full-suite run green or honest PARTIAL with
  recorded UNAVAILABLEs — §9 discipline).
- QA#9 passed (or fix-first list cleared + re-audited).
- M3+ backlog recorded: the M2 deferral-ledger items not absorbed by
  M3 (m3-plan backlog section) + anything M3 surfaces (m3-plan
  "M3-surfaced items" subsection, items (a)-(e)).
- **M3 CLOSED 2026-12-17**: rows 1-9 CLOSED (QA#9 PASS at ca632a0);
  row 10 DONE. Close record = docs/progress.md. Exit state: suite
  VERDICT PARTIAL exit 3 — 15 PASS + 2 PARTIAL recorded, not passes
  (m2-files discrepancy per ADR 0003; exitbrk P5-(a) injection
  UNAVAILABLE on beebjit 0.9.8). No freeze ADR (M3 is not an ABI
  gate — ADR 0004/M2 stands alone).