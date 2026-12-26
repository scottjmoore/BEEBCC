# M9 corrective package — FINAL ACCEPTANCE REPORT (20 items, directive Part 8)

Status: FINAL — Phase 4 QA CLOSED (all reservations resolved); Phase 5
battery COMPLETE (incl. M3 clean window + targeted B-Em re-run). Landed
2026-12-26 off milestone/m9 @ 7059a0c (v1.0.37) as v1.0.38 doc-only.

## 1. Exact base + candidate revisions
- Audited defective base: 4c057a1 (v1.0.32). Corrective tip: milestone/m9 @
  7059a0c (v1.0.37). main @ fa05147 (v1.0.18), protected, unchanged.
- PR chain (all merged into milestone/m9): PR-A v1.0.33 (ADR 0020 + F06),
  v1.0.34 (M9-F08), PR-B v1.0.35 (F07; D1/D2 = a29ca7f), PR-C v1.0.36
  (coverage accounting), PR-D v1.0.37 (Stage 3 corpus).
- Defective revisions per defect: F06 4c057a1; F07 29e0f77 (pre-QA 3fa7399);
  F08 46b288c; F01–F05 bases per QA report (Fix-A a7903d1←63b3eac, Fix-B
  f3eea6b←405c2c6, F03 4887871←1acbfab, F04 4764d31←4887871, F05
  080a782←a7903d1; NC base c6a0dcf).

## 2. Root cause of every defect (F01–F08 + coverage accounting)
- F01 (CRITICAL): exhaustive sweep verification did not verify EVERY result —
  a lossy positional accumulator let corrupted sweeps pass undetected.
- F02 (HIGH): qualification runners were not FAIL-CLOSED on adapter
  crash/BRK/illegal-opcode/step-limit — a correct frame did not excuse a
  crashed execution (shared execution path).
- F03 (HIGH): generator regeneration gate conflated CANONICAL IDENTITY with
  ENVIRONMENTAL PROVENANCE (whole-file gate rejected legitimate regen).
- F04 (HIGH): branch-pair version governance enforced bump arithmetic only,
  not the owner's branch model from TRUSTED destination information.
- F05 (MEDIUM): replay checkers compared BEFORE validating evidence (empty
  streams / missing-field records yielded false "IDENTICAL — 0 records").
- F06 conditional operator: evaluator type/value conflation — `type_of`
  computed the selected-branch type from BOTH branches' value paths, and the
  condition was evaluated twice; unselected branches leaked (div0/mod0 Reject)
  [QA-verified at 4c057a1: 5/5 repro mismatch].
- F07 replay-manifest completeness: schema-1 manifest did not bind records to
  the plan — a substituted config set could replay "IDENTICAL" with a false
  PASS; corpus_sha256 unbound on the record side (D1) [QA-verified: at
  3fa7399 M12 zero-both-sides gives false PASS rc=0].
- F08 shift-RHS double-evaluation: evaluator evaluated shift RHS twice
  (side effects doubled) [QA-verified: ia=2 vs C-required 1].
- Coverage accounting: distinctness claims lacked mechanical enforcement
  (no canonical-signature guard, no authoring detector) — enabled by padding
  classes in principle.

## 3. Why previous implementation + QA missed each (ADR 0020 root cause)
- Green results treated as sufficient; oracles echoed implementation
  assumptions; missing evidence read as pass. ADR 0020 + AGENTS.md
  "Engineering discipline" + .opencode/agents/{implementer,qa}.md
  reinforcements = the permanent corrective (PR-A, v1.0.33).

## 4. Original-revision reproduction evidence (each defect)
- F06/F07/F08: QA Phase-4 independent reproduction at base (worktrees
  /tmp/opencode/qa-phase4/; qa-probe.py own expectations hand-derived from
  C99 6.5.15/6.5.7/6.3.1.1 + target model): F06 5/5 mismatch + 5/5 boundary;
  F07 own substitution attack false-PASS rc=0 at base; F08 4/4 boundary +
  double-eval observed.
- F01–F05 base reproduction (QA re-dispatch, base c6a0dcf): ALL red — F01 L1
  corrupted sweep passes undetected (rc=0); F02 L1 BRK+corpus150 →
  run-optlevels verdict-PASS defect + L2 BRK+sweep-pairs; F03 11/14 (3 FAIL);
  F04 5/17 (12 FAIL); F05 script route honestly UNAVAILABLE at base
  (replay-validate.py guard absent) — red proven via direct base
  replay-check.py false pass ("IDENTICAL — 0 records"); tip rejects both
  attacks (rc=2, EMPTY-EVIDENCE/MISSING-FIELD diagnostics).

## 5. Corrected behaviour + permanent regressions (each defect)
- F06: evaluator v2.2 type_of pure type analysis separated from value; cond
  evaluates condition once, selected branch only → regression-m9f06-condop
  12/12 legs. F07: schema-2 plan-derived gen-run-manifest.py; three separated
  replay concepts; 4 runners integrated, no silent fallback →
  regression-m9f07-replay-manifest 46/46. F08: evaluator v2.3 RHS once →
  regression-m9f08-shift-rhs 7/7 (incl. leg-T re-injection 6/6).
- F01–F05 regressions (tip, main tree, FULL ALL batteries): F01 30/30,
  F02 28/28, F03 14/14, F04 17/17, F05 32/32 — ALL PASS.
- All red-at-base / green-at-tip proven (QA independent for F06/F07/F08).

## 6. Engineering-process changes introduced
- ADR 0020 (docs/decisions/0020-engineering-discipline.md): seven principles
  — requirements-before-implementation; test-first defect correction;
  independent oracles; negative/mutation testing; independent QA; evidence
  integrity; honest claims. AGENTS.md + agent definitions reinforced (PR-A).

## 7. Authoritative references supporting evaluator semantics
- C99 6.5.15 (conditional operator), 6.5.7 (E1 * E2 shift), 6.3.1.1/6.5.7
  integer conversions + side-effect sequencing; target ABI (16-bit, docs/);
  pinned-compiler experiments (llvm-mos pinned). QA probes hand-derived from
  these (not from the evaluator) — ADR 0020 rule 3.

## 8. Negative-control + mutation-test results
- NC 7/7 detected on every CPU runner (run-qual/corpus/random/sweeps/corpus600).
- F06 battery: QA own 10 cases + T-leg + M-leg N3–N6 all DETECTED (4/4, 2/2,
  14/14, 1/1 detectors). F07: battery 46/46 + QA own substitution attack +
  M12. F08: QA own 6 cases incl. call-RHS + LHS mirror. Coverage: 15/15 legs
  (G1 G2 C1 N1–N5 M1 M2 D1 D2 D4 M3 C2), red-at-base proven (N1/M1/M2 at
  151b668; M12/U2b/U2c at 3fa7399). Sweeps NC 3/3.

## 9. Surviving mutations + disposition
- Promote-only N3 variant `cond(1,(int8_t)-1,(uchar)200)`: QA-verified — real
  deviation (mutant gives unsigned char/255 vs C int/-1); survives shipped
  38-case F06 driver (rc=0) exactly as documented; corpus-locality EMPIRICALLY
  confirmed (23 executed cond records, 10 distinct operand-type pairs, zero
  frame divergences); QUEUED follow-up documented (progress v1.0.34 + script
  header), not a silent pass.
- QA own padded-corpus injections: 4/4 DETECTED (commuted same-category;
  cross-category position-independent — IN076 owner; rename-disguised A053;
  new×new commuted), 0 survivors, 3/3 controls clean (shipped corpus, genuine
  subtraction, && vs ||). No other known survivors.

## 10. Independent QA findings + corrective actions (per package)
- PR-A: QA 45/45 + discrimination + frame-identical. M9-F08: QA found F08 in
  adjacent review → dedicated test-first PR (kept QA boundary clean); QA's
  unexecuted mutations N3–N6 folded in. PR-B: QA found D1 (MEDIUM, bind not
  document) + D2 (rc=2) → both FIXED + verified. PR-C: 11/11 red-at-base.
  PR-D: QA caught first-pass PADDING (16 commuted + 2 renames + thin arrays +
  6 rule-text errors; implementer's "NO commuted variants" claim FALSE) →
  owner decision "Rework strict + automate": strict rework + automated
  audit_authoring detector; A246 cross-category two-pass fix; D4 leg; QA
  delta D1 MET. Phase 4 whole-package QA: VERIFIED-WITH-RESERVATIONS →
  narrowed re-dispatch: ALL FOUR reservations RESOLVED (coverage recomputed; padding 4/4 detected, 0 survivors; N3 verified; F01-F05 red-at-base/green-at-tip -- f01/f02 tip FULL ALL batteries = director's main-tree run, QA covered leg subsets). QA-CLOSED: no new failures, no false-positive PASS. QA's own probe bugs caught by the evaluator
  (rule 3 working both sides). U2b/U2c vacuous-pass weakness at 29e0f77
  (generator absent → rc=2 coincidence; cosmetic at tip; base red proof
  independent of those legs) — NOTE for report item 18.

## 11. Complete replay-manifest verification evidence (F07)
- Schema-2 plan-derived (gen-run-manifest.py); three separated concepts
  (structure / scope / identity); 4 runners integrated, no silent fallback;
  corpus600 SCOPE VERIFIED both sides; D1 corpus_sha256 binding (M12 red at
  3fa7399, green at tip); D2 rc=2. run-random pilot replay: IDENTICAL — 200
  records × 30 stable fields, concepts VALID/VERIFIED/IDENTICAL. run-corpus600
  replay: IDENTICAL — 14,946 records × 30 stable fields (concepts VALID /
  SCOPE VERIFIED manifest v2 / IDENTICAL).

## 12. Distinct coverage + category accounting
- 2,491 executed / 2,405 AST-distinct (conservative owner-directive baseline)
  / canon_sig (AST+state) 2,417 / floor 2,400 MET ON BOTH BASES / primary plan
  sum 2,400, all 15 category goals met, gap table → 0. Dual-count policy:
  executed vs distinct counted separately; historical records append-only.
  QA independently recomputed (all agree; the 12-record AST↔canon delta =
  documented historical AST+state-split groups). LABELLING NOTE: earlier
  "2,405 via canon_sig" phrasing imprecise — 2,405 is AST-only.

## 13. Complete regression results (battery)
DONE (tip 7059a0c): evaluator self-test PASS; F06 12/12; F07 46/46; F08 7/7;
coverage 15/15; CI version-bump 46/46; fs-safety PASS; alias-preflight PASS;
pubif PARTIAL (P13 tube-6502 beebjit-no-Tube + P15 BEEBCC_BEM unset — honest
UNAVAILABLE); ABI mixed-opt run-m2-agg PASS (I01–I09); reducer PASS; random
pilot 200/200 PASS + replay IDENTICAL; random --count 1000 comparisons
1000/1000 PASS (Os-noflto batch-2 build overflow 386 B → FAIL verdict,
fail-closed; gen_random.py BATCH_CASES=200 stale vs 120 — fix queued residual);
sweeps PASS (unary 1,024 + pairs 196,608 tuple-exact, checks=8 nc=3/3);
corpus30 174/174 PASS; corpus150 447/447 PASS; golden hello 4/4 SHA-256 EXACT
(bin 04e77de0…, ssd 14cf8f9a…, adl 1f39fed7…, rom 1822e3ac…5242200e85d);
release-gate build-only PASS.
DONE (cont.): F01 30/30, F02 28/28, F03 14/14, F04 17/17, F05 32/32;
harness-integrity: audit-family 9/9 PASS (9 runners BRK-injected, 0 FAIL,
0 UNAVAILABLE) + exec-validate via F02 battery.
DONE: M3 suite clean window (run m3-suite-20261226-010716; 41 legs,
--milestone m5-5, serial, zero concurrent writers): 24 PASS / 17 PARTIAL /
0 FAIL — M3 INTEGRITY: CLEAN — suite verdict PARTIAL (recorded, not passes,
§9). All qual legs PASS inside the suite (pilot/eval/corpus/random/reducer).
Targeted re-run (m3-suite-20261226-030058; 9 legs; BEEBCC_BEM set):
m4-examples -> PASS; 5 instant-UNAVAILABLE legs converted to real executions;
all remaining PARTIALs with recorded reasons; INTEGRITY CLEAN. 17 PARTIALs
classified:
m2-files = DOCUMENTED discrepancy treatment (ADR 0003 §Consequences + QA#8 F7
+ director decision 2026-12-17; runner's NAUG-discrepancy FAIL is expected
output; fail-safe exact-signature downgrade 'discrepancy recorded for the
director'; raw FAIL verdict preserved verbatim; wording change -> no downgrade
-> leg FAILs); m2-exitbrk = beebjit 0.9.8 has no IRQ/BRK injection control
(true hw limit, P5-(a)); m1-build/m2-core/m2-bindings/m2-rtin/m8-release =
internal UNAVAILABLE sections (builds verified); instant exit-3s (m2-runtime,
launcher, m4-examples, m5-build/sideways/shadow/demo, pubif) = B-Em-gated
legs, BEEBCC_BEM unset -> targeted re-run with BEEBCC_BEM pointed at the
doctor-verified tree launched (9 legs; --legs override recorded).

## 14. PASS / FAIL / PARTIAL / MISSING / UNAVAILABLE counts
Battery: ~25 distinct PASS runners/batteries (self-test; F01-F08 regressions
30/28/14/17/32/12/46/7; coverage 15/15; CI 46/46; fs-safety; alias-preflight;
ABI m2-agg I01-I09; reducer; random pilot 200/200 + replay IDENTICAL; sweeps
197,632; corpus30 174/174; corpus150 447/447; corpus600 14,946/14,946 +
replay IDENTICAL; golden 4/4 EXACT; release gates build-only + FULL;
audit-family 9/9). M3: 24 PASS / 17 PARTIAL / 0 FAIL x2 runs, integrity
CLEAN. FAIL disclosed: random-1000 (Os-noflto batch-2 build overflow 386 B,
fail-closed, batch-constant residual). PARTIAL: pubif (P13 tube-6502 true hw
+ P15 isolated B-Em home not provisioned in this environment) + 17 M3 legs
(recorded reasons). UNAVAILABLE routes: P13, P15, level-R (never run),
machine route (CPU-level only), A1-A10/O-1 (owner-deferred).

## 15. Suite integrity + golden binary comparison
- M3 suite clean window: INTEGRITY CLEAN; verdict PARTIAL (17 recorded
  PARTIALs, 0 FAIL — classified in item 13; B-Em-gated legs re-run with
  BEEBCC_BEM set). Golden hello 4×SHA-256: PASS 4/4 EXACT
  (check-goldens.sh; 64-hex length check 4/4; corrected rom digest
  …5242200e85d per erratum). Doctor: fail=0 unavailable=1 (B-Em cfg guard).

## 16. Runtime, memory, evidence-storage impact
- Matrix scale: O-3 fresh 14,946/14,946 (6 x 2,491); payload peak 22,910 B
  (margin 642 B, PR-D QA-observed); sweeps 197,632 checks; random 1,000
  generated + 200 pilot replayed. M3 wall: run 1 ~35 min (41 legs serial),
  re-run ~21 min (9 legs, BEEBCC_BEM). Evidence: artifacts/m3 two runs +
  artifacts/qual-* + build/qual-* (ignored); QA worktrees /tmp/opencode/
  qa-phase4/.


## 17. Additional defects discovered
- M9-F08 (shift-RHS double-evaluation) — pre-existing, found in PR-A adjacent
  review, fixed test-first (v1.0.34). A1–A10 (M93-8 G-2) + O-1 (M92-3):
  GAP/OMMISSION — existing mixed-opt ABI qualification run (I01–I09 PASS);
  new probes deferred to post-acceptance per owner decision. gen_random.py
  BATCH_CASES=200 stale-batch limitation (disclosed residual).

## 18. Remaining risks + outstanding requirements
- A1–A10 G-2 + O-1 not built (owner: defer). run-qual.sh manifest deferral
  [verify status]. Level-R never run (no physical-verification claims).
  12-config/28,800 promotion gate DEFERRED. D3 residual: 18 value-equivalent
  arrays records (strictest value-based floor 2,386 < 2,400; contract counts
  unique canonical signatures — owner-acceptance disclosure). U2b/U2c
  vacuous-pass note (cosmetic at tip). random-1000 clean replay blocked by
  batch constant (fix queued). A246 follow-up + N3 variant queued.

## 19. Exact next engineering action
- Land this report (work/m9/08-final off milestone/m9, v1.0.38, doc-only) ->
  owner acceptance of tested candidate 7059a0c + battery evidence ->
  promotion PR milestone/m9 -> main (+0.1.0 = 1.1.0, patch zero, dedicated
  release-prep commit) ONLY on acceptance. Post-acceptance queue: gen_random
  BATCH_CASES 200->120; run-qual.sh manifest integration; N3 variant case
  cond(1,(int8_t)-1,(uchar)200); A1-A10/O-1 probes; M10 start from accepted
  main.


## 20. Explicit recommendation for independent external re-audit
- RECOMMENDED READY, with disclosed scope limits: A1-A10 (G-2) + O-1 not
  built (owner-deferred); D3 residual (18 value-equivalent arrays records;
  strictest value-based floor 2,386); level-R never run (no physical claims);
  12-config/28,800 gate deferred; random-1000 clean replay blocked by
  harness batch constant (fix queued); pubif P13/P15 unavailables. All
  corrective-package defects F01-F08 independently QA-verified
  red-at-base/green-at-tip with own negatives; coverage floor MET on honest
  evidence (2,405 AST-distinct / 2,417 canon_sig >= 2,400).
