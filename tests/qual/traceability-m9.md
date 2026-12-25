# M9 requirement traceability matrix — BEEBCC-Development-Plan.md §3/§5/§14/§16

Status: **ANALYSIS package** (work/m9/06-requirements-reconciliation @ base
481a21d, milestone/m9 v1.0.29). Produced 2026-12-25. NO compiler changes;
NO corpus expansion; NO ABI implementation — the two PROPOSAL sections at
the end require explicit owner approval before any work starts.

Method: a merged PR is NOT automatic acceptance evidence. Every row below
was verified against the artifact that actually exists (file, runner,
recorded verdict, or progress entry). Verdicts:

| Verdict | Meaning |
|---|---|
| MET | requirement evidenced at the cited revision |
| GAP | required scope not delivered; owner decision pending (staged proposal below) |
| OMISSION | small required item with no evidence at all |
| PENDING | promotion-phase obligation, correctly not yet actionable (promotion suspended) |
| OPEN | blocked on an owner/director decision recorded elsewhere |

PR/revision key (milestone/m9): #20=8b1c366 (v1.0.19 gov) · #21=015e2a1
(M9.0+M9.1, v1.0.20) · #22=4e9af49 (M9.2, v1.0.21) · #23=7cc2120 (M9.3a-i,
v1.0.22) · #24=d4bfc15 (M9.3a-ii, v1.0.23) · #25=7308287 (M9.4a, v1.0.24)
· #26=c6a0dcf (M9.4b, v1.0.25) · corrective Ph1=63b3eac (v1.0.26) ·
Fix-A=405c2c6 (v1.0.27) · Fix-B=1acbfab (v1.0.28) · Fix-C=481a21d
(v1.0.29, owner-approved director landing route).

## A. §5 M9.0 — baseline and reuse inventory

| ID | Requirement (plan ref) | PR / revision | Evidence | Verdict |
|---|---|---|---|---|
| M90-1 | Read-only inventory per Appendix C (plan §5 M9.0 bullet 1) | #21 / 8ad05ed | tests/qual/coverage-index.md (header: read-only; no docs/ edits) | MET |
| M90-2 | Record covered assertions + exact test IDs; stale entries verified before any status change (§5 M9.0 bullet 2) | #21 / 8ad05ed | coverage-index.md §2 (exact runner/leg IDs, levels H/B/C/E) + §3 (2 stale lib-inventory entries VERIFIED, docs owner owns the fix — see OMISSION O-2) | MET |
| M90-3 | Five result classes per feature; compile diagnostics kept separate (§5 M9.0 bullet 3) | #21 / 8ad05ed | coverage-index.md §1 (supported-in-profile / implementation-defined-documented / unavailable / unsupported-by-contract / unresolved; diagnostics note) | MET |
| M90-4 | Exit: compact coverage index + clean repro of ≥1 host oracle + ≥1 target build; ROM gap recorded if missing (§5 M9.0 Exit) | #21 / 8ad05ed | coverage-index.md §4: run-host-oracles.sh PASS 7/7 + hello.bin EXACT 04e77de0… (ssd/adl/rom via check-goldens.sh); §5: beebjit+B-Em present, no ROM gap | MET |

## B. §5 M9.1 — first end-to-end increment (Appendix A pilot)

| ID | Requirement | PR / revision | Evidence | Verdict |
|---|---|---|---|---|
| M91-1 | Pilot files + volatile operands; unsigned wrap / mixed comparison / byte promotion; documented termination (§5 M9.1 item 1) | #21 / 8ad05ed | fixtures/widths.c (Appendix A verbatim), oracle.py, adapter-py65.py, run-qual.sh, README.md | MET |
| M91-2 | Target-width reference independent of compiled C; hand-derived fixtures; expected stream outside the program (§5 M9.1 item 2) | #21 / 8ad05ed | oracle.py (derivation comments per case; `--json/--frame/--case`) | MET |
| M91-3 | -O0/-O2/-Os × explicit LTO on/off, Model B MODE 7; real flags + overrides recorded (§5 M9.1 item 3) | #21 / 8ad05ed | README Configurations (6 configs; requested AND effective parsed from driver echo; payload exact vs Appendix A: 559/569/448/448/535/535 B) | MET |
| M91-4 | Exact frame/case order/completion/limits; raw evidence; corrupt nibble / truncate / duplicate / timeout detected WITHOUT modifying goldens (§5 M9.1 item 4) | #21 / 8ad05ed | NC1-NC7 (README Pre-declared diagnostics; NC5-NC7 added in QA round 17e6f8d); artifacts/qual/<run>/ | MET |
| M91-5 | Clean-directory replay with recorded command; ≥1 MOS route on a configured emulator with normal return; CPU and machine results separate (§5 M9.1 item 5) | #21 / 8ad05ed | replay-check.py + run-qual.sh --replay-of; run-machine.sh (beebjit level E, separate root/verdict, hard-rule-7 path validation) | MET |
| M91-6 | Exit: six complete run records + 18 comparisons + replay + failing controls + independent QA (§5 M9.1 Exit) | #21 / 17e6f8d, edfc486 | README: 18/18 comparisons, NC 7/7; QA corrections round (17e6f8d: venv provisioning + strict expected length); progress v1.0.20 entry | MET |
| M91-7 | Narrow M3 leg only after execution + summary contracts tested (§5 M9.1 Exit) | #21 / 8ad05ed | tests/m3/legs.conf `qual-pilot` (leg 36→37); Fix-B refactor kept it green | MET |

## C. §5 M9.2 — target-width evaluator + frozen corpus

| ID | Requirement | PR / revision | Evidence | Verdict |
|---|---|---|---|---|
| M92-1 | Independent Python evaluator: establish C type → evaluate → destination conversion; no per-declaration-width masking (§5 M9.2) | #22 / 9025aa5 | evaluator.py (promote()/usual_arith()/convert()/trunc_div(); `--self-test`) | MET |
| M92-2 | Rules table implemented: representation, promotions, mixed operands (equal+unequal rank incl. 32-bit long), conversion (mod 2^N; ledger), division (truncate; exclusions), shifts (promote separately; exclusions; LD2), sequencing (observable short-circuit counters), addresses (one live array, one-past, never host addresses), layout (packed ABI facts; no padding) (§5 M9.2 table) | #22 / 9025aa5 | README M9.2 rules-coverage map (rule → function → case IDs: P2/P3/P4, D1-D3/LD6, S1/S3/S4/S5/LD2, Q1/Q2 vside, A1..A5, L1/L2/L3) | MET |
| M92-3 | Separate oracles for exact arithmetic, ABI facts, byte sequences, hardware traces (§5 M9.2) | #22 / 9025aa5 | arithmetic: evaluator.py; ABI facts: corpus abi_facts (measured, extended in #23); bytes: compare-eval.py. Hardware-trace oracle: NOT BUILT (py65 step traces never retained) | OMISSION (O-1) |
| M92-4 | Initial acceptance deck (10 items, type + value) (§5 M9.2 deck) | #22 / 9025aa5 | evaluator.py --self-test 10-item deck (incl. LD5 widened alternative C5) | MET |
| M92-5 | Counterexamples where host and target differ (§2.3 item 2) | #22 / 9025aa5 | run-host-divergence.sh (level H, separate verdict: 3 DIVERGENT + 2 UB-TARGET + 2 AGREE) | MET |
| M92-6 | Frozen initial 30 cases; stable IDs; widen before replacing (§5 M9.3 freeze rule) | #22 / 9025aa5 | corpus30.json (29 executed + S5 evaluator-only; ledger LD1-LD6) + run-qual-eval.sh 174/174 + NC 7/7; corpus150/600 append-only (stage-150 prefixes byte-identical after widening — README) | MET |

## D. §5 M9.3 — deterministic corpus + ABI

| ID | Requirement | PR / revision | Evidence | Verdict |
|---|---|---|---|---|
| M93-1 | 2,400 DISTINCT LOGICAL CHECKS across the 15-category table (§5 M9.3 table, lines 293-310; owner directive Part 4: DISTINCT, not executed records) | #23, #24, S1 stage-1 (work/m9/07-coverage-stage1), S1 stage-2 (work/m9/09-coverage-stage2), PR-C mechanism (work/m9/12-coverage-accounting, v1.0.36), PR-D stage 3 (work/m9/13-stage3-expansion, v1.0.37) | **2,491 executed records = 2,405 UNIQUE AST signatures** — owner floor 2,400 MET (+5 head-room; coverage-account.py). Stage 3: +691 stage-'2400' records = EXACTLY the PR-C gap-table primary-allocation gaps (arith 69 … init 66); ALL 15 per-category gaps → 0; duplicate surplus 86 = 57 cross + 29 within UNCHANGED from stage-1800 (zero new duplicates). Candidate-picked families (deterministic picker, evaluator-accepted at pick time, rule text embeds oracle-computed values). PR-D REWORK (QA padding finding, owner decision strict+automate): independent QA detected that 27 stage-2400 additions were padded — B1: 16 commuted-operand pairs (thin side removed; for new×historical the NEW record was the variant), B2: 2 rename-disguised records (A193≡A053 wffff↔v65535, B187≡B131), B3: thin arrays (6 varr2 zero-index no-ops + AR113/AR132/AR153 same-index doublings), B4: 6 rule-text arithmetic errors (value fields correct) — ALL verified independently, removed and replaced with genuinely-distinct cases (new forms: field comparisons/logical ops/ternary/complement, nibble swap, mask-extract, computed index, ptrsub, new index pairs/products); +10 more rule-text/type-text mismatches fixed. An AUTHORING-REVIEW detector (audit_authoring: commutativity-normalised + name-normalised signatures, hard error) now enforces commuted/rename rejection mechanically (regression legs D1/D2/D4 detect injected variants — D4 = cross-category re-QA condition, M3 proves the detector is the mechanism). Re-QA D1: A246 (commuted IN079 cross-category) replaced; detector extended two-pass cross-category (position-independent historical owners). Counts unchanged (27 in / 27 out + A246 in-place, all unique). GLOBAL cross-category guard UNTOUCHED (HIST_EXECUTED_MAX frozen; every addition i > bound, globally-unique canon_sig). Full matrix re-runs at 2,491 × 6: 14,946/14,946 PASS + NC 7/7 + replay IDENTICAL (runs 20261225T232655Z-952260, 20261225T234800Z-1055998) | MET (G-1 closed by PR-D; rework + D1 fix verified) |
| M93-2 | Staged widening 30 → 150 → 600 → 2,400; count a case once regardless of flags/platforms (§5 M9.3) | #23 (150), #24 (600), S1 stage-1 (1,200), S1 stage-2 (1,800), PR-C (v1.0.36), PR-D stage 3 (v1.0.37) | corpus150.json (150, byte-identical), corpus600.json (2,510 = 669 historical + 531 stage-'1200' + 600 stage-'1800' + 691 stage-'2400' + 19 non-executed; 2,491 executed); stage field; single-count discipline per config; global guard rejects a new addition whose canonical signature repeats any earlier record (N1); historical records append-only exempt (86 surplus stand). Stage-2400 allocation EXACT-enforced (count mismatch = hard error). Determinism 2x --out byte-identical; per-category historical prefixes verbatim; sn-window batch containment verified (batch 12). PR-D rework (QA padding finding): 27 padded stage-2400 additions replaced with genuinely-distinct cases + authoring detector (audit_authoring; legs D1/D2/M3); append-only frozen history untouched. **2,400 stage REACHED** | MET (G-1 closed by PR-D; rework verified) |
| M93-3 | Exhaustive unary byte sweeps + selected 65,536-pair sweeps, batched (§5 M9.3) | #24 / a3bed7a + Fix-A / a7903d1 | run-sweeps.sh: unary 4 ops × 256 (FNV), pairs 3 ops × 65,536 EXACT tuples (+,*, widened u16×u16) × O0/O2; SWEEPS VERDICT: PASS, checks=8, NC 3/3 | MET |
| M93-4 | Checksum batches for speed, rerun mismatches with full tuples; retain data revealing swapped rows / compensating errors (§5 M9.3) | #24 → Fix-A deviation | F01 removed the lossy checksum path entirely: verification is EXACT tuple-by-tuple for every result (stronger than the plan's checksum-then-rerun; deviation recorded + owner-approved in Fix-A). NC legs cover row swaps + compensating errors | MET (recorded deviation) |
| M93-5 | Cross-check the aggregator with an independent implementation (§5 M9.3) | #24 / a3bed7a | sweep-oracle.py: STANDALONE (no evaluator import), independent re-derivation from C/target semantics; FNV KATs + 5 detector controls | MET |
| M93-6 | Baseline 3 opt levels; -O1/-O3/-Oz only after support+semantics verified; -fno-lto for -c; never count silently overridden LTO; record link route (§5 M9.3) | #24 / a3bed7a | run-optlevels.sh: 12/12 configs (frame 594 B every config), SILENT-OVERRIDE → FAIL, -c route verified (driver auto -fno-lto), payloads recorded | MET |
| M93-7 | Extend tests/m2/interop-*: scalar args, first pointer in RS pair, by-value/return register pool, ≥5 B aggregates + hidden sret, pointer args both directions, packed-offset field access, hardware stack, SWSP, mixed -O0/-O2/-Os TUs (§5 M9.3 line 316 first part) | M2 (ABI §3, artifacts/m2/m2-agg-summary-3.txt) | I01-I04 (scalar C↔asm, 3-arg __rc2 both directions, multi-TU externs) + I05-I09 (4 B pool by-value/return; 8 B sret; 8 B by-value→pointer; pointer-arg both directions; hw-stack + SWSP balance); run-m2-agg.sh (main -O0 / cfuncs -O2 / tu2 -Os + hand asm, all -fno-lto -c); NMOS scan + NOP check. Detail in Appendix 2 | MET |
| M93-8 | Remaining line-316 items: by-value/return function pointers, volatile effects, spill args, saved-register probes, single-pass LTO vs mixed-object comparison, defective asm caller proving detection (§5 M9.3 line 316 second part) | — | NOT implemented (tests/m2/ read-only for this analysis package). Gap list + implementation PROPOSAL in Appendix 2 — owner scope approval required first | GAP (G-2) |

## E. §5 M9.4 — generated cases and reduction

| ID | Requirement | PR / revision | Evidence | Verdict |
|---|---|---|---|---|
| M94-1 | Versioned deterministic generator of typed expression trees; bounded depth/budget; randomness host-side only (§5 M9.4 item 1) | #25 / 75158e4 | gen_random.py v1 (--max-depth/--max-nodes; random.Random(seed); --determinism-gate: same seed → same bytes verified) | MET |
| M94-2 | Reject UB/unspecified/impl-defined without documented oracle; validate intermediates; reject-reason histogram (§5 M9.4 item 2) | #25 / 75158e4 | reject_histogram in corpus JSON (pilot: 8 shift-count + 5 zero-divisor); ledger exclusions recorded never guessed (LD1-LD6 boundary) | MET |
| M94-3 | Pilot 100; scale to 1,000 only after same-seed-same-bytes; benchmark 100-batch before overnight cap (§5 M9.4 item 3) | #25 / 75158e4 | random100-seed20261225.json (committed, 100 executed); scale 1000: 2000/2000 + gate first; ~87 checks/s measured | MET |
| M94-4 | 100,000 checks/night capability; batched images; wall-time/disk quota; publish completed/rejected/unrun (§5 M9.4 item 4) | #25 / 75158e4 | run-random.sh quotas (--wall-time-secs/--disk-quota-mb; quota stop = PARTIAL, never pass; published counts); ~19 min for 100k measured. Nightly schedule = owner decision: ON-DEMAND (a550d44 companion) | MET (capability; owner ops decision recorded) |
| M94-5 | Csmith / GCC torture / LLVM fixture review (licence, pin, target assumptions, runtime) (§5 M9.4 item 5) | #26 / d986d57 | external-fixtures-review.md (GCC GPLv3+ runtime-exception analysis; Csmith BSD-2-clause 2007-2018 verified; LLVM Apache-2.0-with-exception; 16-bit-int checksum insufficiency stated). Vendoring = owner KEEP OUT (a550d44) | MET |
| M94-6 | Reduction: remove unused code, simplify while preserving preconditions+failure; record seed, generator revision, flags, original+reduced source, derivation, disassembly (§5 M9.4 item 6) | #26 / d986d57 | reducer.py (stage A isolation + stage B bounded simplification, 3 gates/candidate; records all §5 item-6 fields in classify chain; NC3/NC4 gate integrity) | MET |
| M94-7 | Rerun on repo driver AND pinned platform compiler; CPU vs emulator; classify frontend/optimisation/backend/ABI/library/loader/harness/unresolved (§5 M9.4 item 7) | #26 / d986d57 | run-reducer.sh: byte-identical raw images (driver vs direct-clang), CPU == emulator frame, classification HARNESS recorded; --no-machine → honest PARTIAL | MET |

## F. M9 gate (plan §5, line 328 — six criteria)

| ID | Criterion | Evidence | Verdict |
|---|---|---|---|
| G1 | No unexplained wrong result in the declared passing subset | All runners green at the dossier revision (v1.0.25: 18/18, 174/174, 447/447, 4014/4014, sweeps, 12/12, 200/200+2000/2000); O2 perf finding recorded non-correctness. NOTE: the full matrix has NOT been re-run on the post-Fix-B/C tree (v1.0.29) — the Fix-B refactor touched all nine runners; only regression legs + family audit + run-random pilot were re-executed. Full-matrix rerun on the final candidate is a promotion prerequisite (see O-3) | PENDING |
| G2 | Documented unresolved defect remains red for that capability | impl-defined-ledger.md LD1-LD6 open pending contract fix; re-classified every run (startup gate); never guessed/counted | MET |
| G3 | Every known failure has a replay and an owner | Replay: --replay-of on every runner + replay-validate.py (F05); negative controls c6a0dcf preserved (artifacts/qual-m9-phase1/); owners recorded in progress entries. M3-suite wiring of regressions = Phase-3 item (recorded pending, O-4) | MET |
| G4 | QA reproduces at least one intentional failure independently | M9.4b gate-criterion-4 closed: TWO independent reproductions (official demo R0001 >>→<< seed 20261225 + QA-devised R0003 <<→>> seed 20261226, progress v1.0.25); corrective-phase QA independently reproduced all five audit findings | MET |
| G5 | Add cases for every fixed regression | F01-F05 regression suites: 30 (F01) + 32 (F05) + 28 (F02 L1-L16) + 17 (F04) + 14 (F03) cases; all fail-on-c6a0dcf by design (evidence preserved) | MET |
| G6 | Preserve freestanding scope; separately list implementation-defined features and unavailable atomics | feature-table.md (atomics UNAVAILABLE — G_ATOMICRMW_ADD, not a pass; heap DISABLED BY DESIGN); ledger LD1-LD6; SPEC §7 contract | MET |

## G. §3 — evidence contract

| ID | Requirement | Evidence | Verdict |
|---|---|---|---|
| E3-1 | Levels H/B/C/E/R used; one record per case/config/engine/attempt; first failures preserved; timeout/crash/malformed/missing = failure (§3.1) | C: py65 runners; E: run-machine/run-reducer; H: run-host-divergence; B: build gates. R (real machine) NOT run — owner route, honest outstanding item, never a pass (ADR 0010 labelling). Records: obs.py/obs-eval.py one-per-case×config; c6a0dcf + dev-FAIL runs preserved | MET |
| E3-2 | Pre-declared expected negative diagnostics (§3.1) | README diagnostic tables (QUAL-DIAG/EVAL-DIAG/SWEEP-DIAG/EXEC-DIAG/REDUCER classes); every NC asserts the intended class | MET |
| E3-3 | Layout: tracked tests/qual/; disposable build/qual/<run>/<case>/<config>; retained artifacts/qual/<run>/; unique run IDs; destructive reuse refused; generated evidence/ROMs/secrets out of Git (§3.2) | README Evidence layout; fresh dirs per config (memory-report collisions); exit 2 on reuse; artifacts/ + build/ gitignored | MET |
| E3-4 | Required evidence fields incl. revision/dirty, hashes, argv, cwd, toolchain/SDK, manifest+linker hashes, target/mode/opt/LTO requested+effective, memory/stack, engine/version, completion, limit, seed, oracle version, expected/actual bytes, rc, verdict; explicit inapplicability; no absolute home paths (§3.3) | schema-1: 21 stable fields; schema-2: 30 (29+seed) — codified sets (F05); home-path scan of committed records: clean | MET |
| E3-5 | Suite summary reports unique program IDs, vectors, attempted executions, checks and verdict lines SEPARATELY; repeated assertions do not increase coverage (§3.3) | README Verdicts (programs=1, expressions=3, configs=6, comparisons=18, checks=18, NC=7 reported separately); corpus counts are EXECUTED RECORDS per stage field (distinct logical checks = the unique-AST count — see Appendix 1 QA-corrected accounting) | MET |
| E3-6 | M3 manifest grammar; short deterministic leg for regular use; long fuzzing/measurement as separate bounded entry points (§3.4) | legs.conf: qual-pilot/qual-eval/qual-corpus/qual-random/qual-reducer (bounded legs); run-corpus600/run-sweeps/run-optlevels/run-random-scale standalone (no leg) | MET |
| E3-7 | Aggregate outcomes PASS=0 / FAIL=1 / PARTIAL=3; FAIL > PARTIAL > PASS precedence; underlying verdict parsed, not masked (§3.4) | Every runner emits its VERDICT line + exit 0/1/3; quota stop = PARTIAL; UNAVAILABLE never a pass (run-random, run-reducer --no-machine, run-machine) | MET |

## H. §14 — regression matrix, filesystem safety, goldens, triage

| ID | Requirement | Evidence | Verdict |
|---|---|---|---|
| R14-1 | §14.1 qualification-harness row: before review = oracle tests, pilot, malformed data, deliberate timeout, replay; before promotion = deterministic corpus, measured generated sample, machine cross-check | All present: NC suites (malformed/timeout/replay), corpus600 deterministic, M9.4a measured sample, machine cross-check (run-reducer CPU==emulator + run-machine). Driver/runtime rows are pre-M8 scope (fs-safety suite + m2 legs) | MET |
| R14-2 | §14.2 filesystem safety stays a permanent release condition (F-13…F-26 invariants) | tests/driver/run-fs-safety.sh (65 cases, fs-safety leg) — pre-existing, untouched by M9; M9 made no driver changes | MET |
| R14-3 | §14.3 rebuilt reference artifacts (hello.bin/ssd/adl/rom SHA-256) + automatic digest-length check (erratum guard) | tests/qual/check-goldens.sh: 4 rebuilds in isolated fresh dirs + 64-hex length check; M9.0 repro EXACT (coverage-index §4) | MET |
| R14-4 | §14.4 triage order (preserve first failure → verify completion → minimise → assign layer → fix cause) | Process recorded in progress entries; reducer classification chain implements layer assignment (frontend/optimisation/backend/ABI/library/loader/harness/unresolved) | MET |

## I. §16 — completion and release checklist

| ID | Item | Status | Verdict |
|---|---|---|---|
| C16-1 | Before intermediate PR: base on intended milestone, one patch both mirrors, scope/results/controls recorded, unavailable visible, clean diff, checks pass | Verified per PR #20-#26 + corrective Ph1/Fix-A/Fix-B (each has a dedicated bump commit; UNAVAILABLE honest; CI fixtures green) | MET |
| C16-2 | Before milestone merge: EVERY required package accounted for by PR, tested revision, evidence; owner-approved scope changes explicit | This matrix is that accounting. Scope narrowing recorded: M9.3a-i stage-150-only (director), M9.4 strand split (director), nightly ON-DEMAND + vendoring KEEP OUT (owner a550d44), Fix-C landing route (owner 2026-12-26) | PENDING (delivered here; promotion still suspended) |
| C16-3 | Candidate: both mirrors = next minor of main, patch zero; source = dedicated milestone branch | 1.1.0 candidate NOT prepared (promotion suspended after owner rejection a550d44) | PENDING |
| C16-4 | Actual candidate tree tested after release preparation; final branch comparison + runner integrity + version CI agree | Not applicable until candidate prepared | PENDING |
| C16-5 | Full result with PASS/FAIL/PARTIAL/MISSING/unavailable IDs + integrity disposition; every unexpected difference explained | Not applicable until promotion run (see G1: full-matrix rerun on final candidate required first) | PENDING |
| C16-6 | Golden comparison, machine evidence, installed consumer run, benchmarks, rollback, release notes attached | Not applicable until promotion (benchmarks = M10 scope per §2 table) | PENDING |
| C16-7 | Independent QA verdict + owner acceptance identify exact candidate and main base | Owner REJECTED the v1.0.25 dossier (a550d44, 2026-12-26); corrective work landed since; re-acceptance pending a fresh candidate | OPEN |

## J. Audit findings F01-F06 + F08 and their fixes (accounted-for rows)

Independent external audit reproduced five defects at c6a0dcf (progress
v1.0.26 entry; green qualification results were insufficient —
deliberately defective programs received PASS). F06 was reproduced by
the subsequent independent audit (ADR 0020 family, 2026-12-26) at
4c057a1 (v1.0.32). M9-F08 (shift-RHS double-evaluation) was found by
independent QA during the PR-A adjacent review at 46b288c (v1.0.33);
PRE-EXISTING (also verified at 4c057a1 — NOT an F06 regression).
M9-F07 (replay-manifest) is being fixed in PR-B; its row is added when
that package lands.

| ID | Finding | Fix / revision | Evidence | Verdict |
|---|---|---|---|---|
| F01 | CRITICAL — sweep dead-window: 32-bit shift-1 accumulator leaves y_i·2^(255−i)≡0 (mod 2^32) for i≤223; 224-position dead window per row; oracle mirrored the lossy spec | Fix-A / a7903d1 (v1.0.27) | Accumulator + mirrored spec REMOVED; exact tuple-by-tuple verification is the only pairs mode; regression-m9f01 30/30 (owner NC matrix incl. dead-window boundary 223 + visible window); still-FAIL-on-c6a0dcf preserved | accounted |
| F02 | HIGH — crashed programs pass: run-optlevels + run-sweeps read only captured_hex, never adapter rc/status; BRK after output → PASS | Fix-B / f3eea6b (v1.0.28); run-sweeps fail-closed early in Fix-A | exec-validate.py shared fail-closed validator (all 9 runners + reducer.py); rc captured immediately, rc/status independent, all five declared failure classes; regression L1-L16 28/28 + dynamic family audit 9/9; still-FAIL preserved | accounted |
| F03 | HIGH — generator reproducibility: sys.version in corpus JSON; whole-file sha256 couples provenance to identity; regen under 3.12.16 fails | Fix-C / 4887871 (v1.0.29) | CANONICAL_IDENTITY_FIELDS (21) vs PROVENANCE split; --check compares stable serialisation + fixture hashes; committed corpus byte-identical; Python policy 3.12.x/3.14.x verified, 3.13.x honest UNAVAILABLE; regression 14/14 incl. L3v value-flip | accounted |
| F04 | HIGH — governance: pair_policy accepted feature→main, cross-milestone, malformed names; 3 audit combos passed | Fix-C / 4764d31 (v1.0.29) | Trusted-destination policy (--expected-milestone + --allow-maintenance); work/mN→matching milestone only; promotion only from expected milestone; immutability step; CI suite 23→46; regression 17/17; owner-approved director landing route recorded (governance files self-change is blocked from ordinary PR by design) | accounted |
| F05 | MEDIUM — empty replay: two empty files → IDENTICAL 0 records rc=0 | Fix-A / 080a782 (v1.0.27) | replay-validate.py validates BEFORE comparison (codified field sets from emitters + §3.3); rejects rc=2 pre-declared; --manifest completeness optional (loud REPLAY-WARN without); replay identity ≠ test success preserved; regression 32 cases | accounted |
| F06 | HIGH — conditional-operator type/value coupling: the evaluator `cond` EXECUTED pure unselected branches to establish their type (rejecting well-defined programs — unselected division/remainder by zero, invalid shift counts) and ASSUMED compatible branch types when the unselected branch was impure (selected branch type verbatim — no promotion, no usual arithmetic conversion, no destination conversion). External audit reproduced at 4c057a1 (pinned compiler O0 AND O2, normal completion — compiler NOT implicated): E1 `sizeof(c?x:(y=1))` → 1 byte instead of 2 (promoted int); E2 `(c?-1:(u=1u))<0` → 1 instead of 0 (unsigned wins, -1→65535); E3 `c?7:(1/zero)` → Reject instead of 7 (unselected branch never evaluated). | PR-A / this package (evaluator v2.2): PURE type analysis `type_of()` + `cond_common_type()` (C99 6.5.15: promotions + usual arithmetic conversions; pointer/null subset; fail-closed Reject — never guessed) + condition evaluated exactly once + ONLY the selected branch executed + selected value converted to the established common type; type/value/effects/rejection separated (concerns A-E). Adjacent `eval_expr` kinds inspected — `cond` was the only type/value-coupled instance. | regression-m9f06-condop.sh 38 cases (16 repro MUST mismatch at 4c057a1 — original failure evidence preserved build/qual-regression/f06-evidence/repro-at-4c057a1.txt; 19 boundary preserve; 3 newcap honest NOTEs) + tamper leg (type-analysis mutation DETECTED, ADR 0020 rule 4); evaluator self-test 170 checks PASS; run-qual-eval 174/174 + NC 7/7; stage-2 `!` CF077-CF080 re-run effective. corpus600 CPU matrix NOT re-run — frame provably byte-identical (self-test cross-checks all 1,819 records' type+value); full-matrix rerun remains the Phase-5/O-3 promotion prerequisite. | accounted |
| F07 | HIGH — replay-manifest completeness: manifest schema was ONLY {"record_count", "cases"} — no configuration dimension, no case×config membership, no batch membership, no config↔flags check, no target/engine identity. Audit attack at 29e0f77 (v1.0.34): O0-flto→O3-flto substitution in two identically-broken streams + original-scope manifest → "completeness verified" rc=0 with the required config ENTIRELY MISSING (record count + case set unchanged). | PR-B / this package (v1.0.35): versioned manifest_schema 2 (full execution scope: work/plan, corpus id+version+sha, case ids, config ids with requested AND effective opt/LTO, target/mode, engine+evidence level, case×config membership — sparse supported — batch plan, record count, generator, seed, input identities; strict unknown-field rejection); gen-run-manifest.py derives the expected matrix from the PLAN BEFORE execution (CLI has no observation input — never built from the output it validates; fail-closed on missing inputs/inconsistent plans); replay-validate.py validates BOTH sides (membership/settings/identity/batch/corpus version+CONTENT sha (QA D1/M12)/fixture/seed) and reports the THREE concepts separately (structure / scope / identity); key-aligned (case,config) comparison (order-insensitive membership by documented policy); faithful FAILED-run replay labelled not-a-successful-qualification; v1 legacy accepted + LEGACY-V1 label (execution scope NOT verified), history never rewritten; runner integration: run-corpus600/qual-eval/corpus/random auto-derive + fail-closed replay --manifest (run-qual.sh deferred: schema-1 pilot, no corpus plan, replay explicitly UNVERIFIED). | regression-m9f07-replay-manifest.sh 46 cases (N1-N27 + M12 corpus_sha256 binding negatives each REJECT for its intended diagnostic incl. exact substitution/missing-config/duplicate-pair/config-identity/settings/batch/corpus/seed/fixture/schema/type/unknown-field/contradiction; P1-P6 positives incl. sparse + reordering policy + legacy compat + failed-run labelling; U1 scope-layer independence; U2 generator oracle vs hand-derived expectation + independent input re-hash; U2b/U2c fail-closed with rc=2 pinned (QA D2)) — RED at base 29e0f77 (9/45; evidence build/qual-regression/f07-evidence/battery-at-base-29e0f77.txt + base-repro-29e0f77.txt); QA follow-up: M12 FALSE-PASS at 3fa7399 (d1-repro-3fa7399.txt; battery-d1-red-3fa7399.txt — M12/U2b/U2c red) → corpus_sha256 bound + generator rc=2 → 46/46 + d1-closed.txt rc=2 MANIFEST-CORPUS-SHA; attack closed (attack-closed-v2-manifest.txt rc=2 MANIFEST-CONFIG-UNKNOWN/MISSING); f05 32/32 preserved; run-corpus600 replay IDENTICAL 10800×30 SCOPE VERIFIED + run-qual-eval 174/174 + run-corpus 447/447 + run-random 200/200 replays VERIFIED. | accounted |
| F08 | LOW/MEDIUM — evaluator shift-RHS double-evaluation: the bin branch evaluated a shift's right operand TWICE (type/value pass + shift-count pass); C99 6.5.7 evaluates it EXACTLY ONCE — an impure RHS fired its side effects twice and the second read could see a mutated env (wrong count). Found by independent QA during the PR-A adjacent review at 46b288c (v1.0.33); PRE-EXISTING — identical code verified at 4c057a1 (NOT an F06 regression). QA probe `1 << (comma(assign ia+=1,2))` → ia=2; C requires ia=1. No corpus frame impact (no corpus case exercises an impure shift RHS). | F08 follow-up / this package (evaluator v2.3): the first evaluation already yields rt/rv — rv feeds the shift value, rt still drives promote(rt); the redundant RHS re-evaluation REMOVED. Pure-RHS type/value unchanged (rv == b for pure RHS). | regression-m9f08-shift-rhs.sh 23 cases (6 repro MUST mismatch at 46b288c; 17 boundary preserve — constants/variables/uint8+int8 promotion/16+32-bit/shift-by-0/wider RHS/nested pure + recorded Reject/Ledger exclusions; tamper leg: re-injected double-eval DETECTED 6/6, 17 pure boundary unaffected) + 9 F08 self-test rule checks + QA N3-N6 mutations folded into regression-m9f06-condop.sh leg M (N3 skip-promotion / N4 no-to_common / N5 unselected-evaluated / N6 Reject-swallowed — all 4 DETECTED; F06 fix unchanged, 12/12 legs). FRAME-IDENTICAL: corpus30/150/600 frames byte-identical base vs fix; self-test cross-checks all 1,800 executed records type+value; run-qual-eval 174/174 + NC 7/7; ledger 6/6. corpus600 CPU matrix NOT re-run — frame provably byte-identical; full-matrix rerun remains the Phase-5/O-3 promotion prerequisite. | accounted |

## Summary

| Verdict | Count | IDs |
|---|---|---|
| MET | 55 | M90-1..4, M91-1..7, M92-1/2/4/5/6, M93-1..7, M94-1..7, G2..G6, E3-1..7, R14-1..4, C16-1, F01..F08 |
| GAP | 1 | G-2 (M93-8: line-316 ABI remainder). G-1 (M93-1/M93-2: 2,400 DISTINCT target) CLOSED by PR-D stage 3 (work/m9/13-stage3-expansion, v1.0.37): 2,405 unique ASTs, all category gaps 0; PR-D rework (QA padding finding B1-B4) removed 27 padded additions, replaced genuinely, detector-enforced |
| OMISSION | 1 | O-1 (M92-3 hardware-trace oracle not built) |
| PENDING | 6 | G1, C16-2..C16-6 (promotion-phase, correctly suspended) |
| OPEN | 1 | C16-7 (owner re-acceptance after rework) |

Rows assessed: 63 = 56 requirement rows + 7 audit-finding rows (F07 row
delivered by PR-B, work/m9/11-replay-manifest, v1.0.35).
Requirement rows: MET 47 · GAP 1 · OMISSION 1 · PENDING 6 · OPEN 1.
Audit rows: 7/7 accounted. Overall MET/accounted: 55 of 63.

---

## Appendix 1 — coverage gap by category + staged-delivery PROPOSAL

**UPDATE 2026-12-26 (M9 corrective PR-C — coverage-accounting
enforcement + Stage 3 readiness; work/m9/12-coverage-accounting,
v1.0.36):** OWNER DIRECTIVE Part 4 (definitive): the S1 target is
**2,400 DISTINCT LOGICAL QUALIFICATION CHECKS** — NOT 2,400 executed
records. Stage 2: 1,800 executed / **1,714 unique ASTs** / 86
duplicate surplus; remaining **AT LEAST 686 distinct checks** before
category-specific gaps. Executed records may exceed 2,400 at Stage 3 —
acceptable (append-only). PR-C delivered MECHANISM + READINESS (no
corpus expansion; no compiler changes):

1. **Global duplicate detection** — `GLOBAL_DISTINCT_GUARD`
   (gen_corpus.py): a NEW addition (executed position i beyond the
   frozen `HIST_EXECUTED_MAX` stage-1800 bound) whose canonical
   signature repeats ANY earlier record (frozen30, any category, any
   stage, exclusions included) is a hard error — cross- OR
   within-category. Test-first: synthetic cross-category duplicate
   (arith A001 -> control flow i=113) PASSED at base 36fd5ec
   (evidence build/qual-regression/prc-evidence/base-repro-36fd5ec.txt)
   and is REJECTED after the fix. Historical duplicates are
   append-only exempt (never flagged; the 86 surplus stand).
2. **Canonicalisation rules** — signature = (AST, prelude, stmts,
   form), compact JSON. Preserves operator, operand/evaluation order,
   type widths, signedness, casts, literal boundaries, enum names,
   variable names/indices, statement order, prelude STATE. Same AST +
   different state = DIFFERENT check (12 historical groups; guard
   accepts — regression N5). cvar excluded (printing only). LIMIT:
   the signature is a MINIMUM — cosmetic renaming / redundant casts /
   repeated constants change it but are prohibited authoring routes
   (owner directive), not detectable duplicates.
3. **Counting policy** — a check counts ONCE toward the global
   distinct requirement (unique-signature count, surplus-free by
   construction); per-category allocation uses a single PRIMARY
   category (first carrier in corpus order); secondary memberships
   disclosed (2ndry column), never allocated. Representation R1-R5
   sit OUTSIDE the plan table — contribution reported SEPARATELY
   (5 records / 5 unique ASTs; included in the global 1,714 total).
4. **Dual counts (never conflated)** — executed 1,800 (1,795 plan +
   5 representation); unique AST 1,714 (owner baseline); canonical
   (AST+state) 1,726; surplus 86 = 57 cross + 29 within (PR-C
   attribution; QA-cited 62/24 differs in frozen-30 attribution only —
   totals identical); remaining >= 686. Tool: coverage-account.py
   (--json pins in regression G2).
5. **Semantic-duplicate inspection** — 2 same-(cat,type,value,rule)
   distinct-AST groups (B024/B040 XOR-self: semantically THIN;
   CF008/CF009 switch scrutinee 9 vs 0: defensible); 38 commuted-
   operand pairs (retained — operand order is evaluation-relevant —
   but flagged thin; PR-D must not add commuted variants); 137
   (cat,value) groups span multiple result types (type-differentiated
   = meaningful, not duplicates). AST uniqueness is the MINIMUM, not
   proof of semantic diversity.
6. **Determinism + stable identities** — 2x --out byte-identical;
   shipped corpus600/corpus150 + all generated fixtures UNCHANGED
   after regeneration (regression C1).
7. **Regression** — regression-coverage-accounting.sh, 11 legs
   (G1/G2/C1 controls; N1-N5 incl. state preservation; M1/M2
   mutation-proven; C2 accounting tamper). RED at base on N1/M1/M2 by
   design; GREEN at fix (11/11).

**PR-C coverage-gap table (PR-D input)** — per plan category: goal,
executed records, unique ASTs touching the category (any membership),
PRIMARY-assigned distinct (counting policy), secondary memberships
(disclosed), remaining distinct gap (goal - primary). Gaps sum to
691 (primary basis; representation not allocated — the owner's
global figure is 2,400 - 1,714 = 686):

| Plan category | Goal | Executed records | Unique ASTs (any) | Primary distinct | 2ndry | Gap (distinct) |
|---|---:|---:|---:|---:|---:|---:|
| Integer arithmetic | 250 | 188 | 181 | 181 | 0 | 69 |
| Signed/unsigned conversions | 250 | 188 | 186 | 186 | 0 | 64 |
| Promotions | 150 | 113 | 113 | 112 | 1 | 38 |
| Bitwise | 200 | 148 | 147 | 147 | 0 | 53 |
| Shifts | 150 | 113 | 110 | 108 | 2 | 42 |
| Pointers | 200 | 149 | 148 | 148 | 0 | 52 |
| Arrays | 150 | 112 | 111 | 106 | 5 | 44 |
| Structures/unions | 200 | 149 | 145 | 145 | 0 | 55 |
| Bitfields | 150 | 112 | 112 | 102 | 10 | 48 |
| Function pointers | 100 | 74 | 73 | 71 | 2 | 29 |
| Variadic calls | 100 | 74 | 74 | 67 | 7 | 33 |
| Recursion and stack | 100 | 74 | 71 | 71 | 0 | 29 |
| Control flow | 150 | 114 | 110 | 110 | 0 | 40 |
| Volatile access | 100 | 74 | 73 | 71 | 2 | 29 |
| Initialisation | 150 | 113 | 112 | 84 | 28 | 66 |
| (representation — M9.2 rule, outside table) | — | 5 | 5 | — | — | separate |
| **Total (plan categories)** | **2,400** | **1,795** | — | **1,709** | — | **691** |

Global distinct: 1,714 unique ASTs (1,709 plan-primary + 5
representation; R4's signature is shared with promotions but
corpus-order primary owner is representation). Remaining to 2,400:
**>= 686** (owner global framing) / 691 on the primary-allocation
basis. PR-D must satisfy BOTH the global distinct floor and the
per-category gaps above, with GLOBALLY unique canonical signatures.

**UPDATE 2026-12-26 (M9 corrective PR-D — Stage 3 corpus expansion;
work/m9/13-stage3-expansion, v1.0.37): STAGE 3 DELIVERED. The gap
table above is CLOSED: +691 stage-'2400' records (EXACTLY the
primary-allocation gaps, per category) take the corpus to 2,491
executed / **2,405 unique ASTs** (floor 2,400 MET, +5 head-room) /
canonical 2,417 / surplus 86 = 57 cross + 29 within UNCHANGED (zero
new duplicates) / ALL 15 per-category gaps 0 / primary sum 2,400.**
Method: deterministic candidate-picked families under the exact
stage-2400 guard semantics (per-category AST + GLOBAL canon_sig,
corpus order), every candidate evaluated with the independent
evaluator at pick time (fail-closed skip on Reject/Ledger/unemittable),
rule text embedding the oracle-computed value. Append-only:
historical per-category executed prefixes verbatim; HIST_EXECUTED_MAX
+ guard baseline untouched; stage-2400 allocation EXACT-enforced by
the generator. Batch split recomputed (21 × ≤ 120); sn-window
containment re-verified (batch 12). (The original PR-D report claimed
"NO commuted-operand variants / genuine distinctness" — QA
independently falsified this; see the REWORK update below.)

**REWORK UPDATE 2026-12-26 (PR-D rework — QA padding finding; owner
decision "strict + automate"):** independent QA detected 27 padded
stage-2400 additions: **B1** 16 commuted-operand pairs (new×new ST148/
152, ST149/157, ST150/161, ST151/166, ST154/158, ST155/162, ST156/
167, ST160/163, ST195/199; new×historical B115/156, B086/174,
AR024/131, AR062/151, AR087/152, ST049/168, ST091/165 — thin side
removed), **B2** 2 rename-disguised (A193≡A053, B187≡B131), **B3**
thin arrays (AR127/129/130/147/149/150 varr2 zero-index no-ops +
AR113/132 doublings; AR153 same-class caught in rework), **B4** 6
rule-text arithmetic errors (A202/A206/A220/A225/A187/B196; values
correct). All findings independently re-verified, then removed and
replaced with genuinely-distinct cases (structs 11: comparisons/
equality/inequality/&&/||/ternary/field+literal/complement/NOT/
×literal; bitwise 3: nibble swap, ~(s7f&s80), mask-extract>>4; arrays
12: computed index, 2 ptrsub, new index pairs/products, strlit−carr;
arith 1: lu32max%v32b) — all state-safe (pure reads / idempotent
stmts), all evaluator-verified, 3 historical AST collisions caught and
re-picked. **10 additional rule/type-text mismatches fixed** (the 6
B4 + ST163/AR113/AR132/AR151 type vocab). New **AUTHORING-REVIEW
detector** (gen_corpus.py audit_authoring, hooked at stage-2400 build):
commutativity-normalised + name-normalised signatures — hard error on
commuted/rename-disguised stage-2400 additions; regression legs D1/D2
(injected variants rejected) + M3 (detector off → accepted) prove the
mechanism; the detector even self-caught one replacement (s7f|s80
commutes historical B078) during verification. Counts UNCHANGED
(27 in / 27 out): 2,491 executed / 2,405 unique / 2,417 canonical /
86 = 57+29 / gaps 0 / primary 2,400 / remaining -5. Full matrix
re-run: 14,946/14,946 PASS + NC 7/7 (run 20261225T232655Z-952260);
replay IDENTICAL (manifest v2 SCOPE VERIFIED); payloads max 22,910 B
(margin 642, b19 — QA re-QA observed figure, D2 correction; the
implementer's range-based estimate 22,922/630 is conservative);
sn-window batch 12; regression 15/15. Re-QA condition D1 (A246
cross-category commutation of IN079): FIXED — A246 replaced
(v16b - vneg = 10001, allocation unchanged), detector extended
two-pass cross-category (position-independent historical owners;
logical/comparison ops excluded from the commutative set), leg D4
added (RED at 151b668 proven / GREEN with extension); matrix re-run
14,946/14,946 + NC 7/7 (run 20261225T234800Z-1055998), replay
IDENTICAL. D3 disclosed residual: 18 value-equivalent kept arrays
records (AST-distinct under the contract's canonical-signature
counting; strictest value-based floor 2,386) — README stage-3
section.

**UPDATE 2026-12-26 (M9 corrective Phase 2b S1 stage-2):** STAGE 2
(1,200 → 1,800, +600) is DELIVERED by work/m9/09-coverage-stage2 —
the table below is refreshed with the measured post-stage-2 numbers
(largest-remainder allocation of +600 over the post-stage-1 gaps:
arith 61, conv 60, promo 37, bitwise 52, shifts 37, ptrs 50, arrays
38, structs 51, bitfields 38, fptrs 26, varargs 26, recursion 26,
control 36, volatile 26, init 36). Stage 3 (+600) remains queued.
This package also fixed the discovered evaluator `!` C99 inversion
(final-report item 8): evaluator.py v2.1, self-test rule, and four
load-bearing corpus `!` cases (CF077-CF080) — a `!` case under the
old inverted oracle flips the expected value and the matrix FAILs
(differential proof in tests/qual/README.md).

**QA CORRECTION 2026-12-25 (coverage accounting — DISCLOSURE ONLY;
corpus/evaluator/matrix/generator UNCHANGED):** an independent recount
over corpus600.json (AST signature = repr(tuple(ast)); reconciles with
the QA recount) finds **1,800 executed records but only 1,714 UNIQUE
AST signatures** — 86 duplicate surplus = **62 cross-category + 24
within-category**. Historical (base a9beefb, 1,200 executed): surplus
61 = 37 cross + 24 within; the stage-2 contribution is +25, ALL
cross-category (0 new within-category duplicates — the per-category
guard held). 25 cross-category signature groups touch stage-2, covering
33 stage-2 records: 17 duplicate a historical signature (all
cross-category) + 8 signatures shared between two stage-2 records
across categories (16 records). The per-category table below counts
RECORDS per category; the distinct-logical-check figure is the unique
AST count (1,714) — the earlier "executed (unique)" framing and the
"count once" rule were INFLATED when the same AST is tallied in two
categories. Generator guard gap: the distinct-AST guard is
PER-CATEGORY only (verified in-memory: a synthetic arrays→control
duplicate passes the stage-1800 builder without error) — a global
cross-category guard for new additions is a Stage-3 item; existing
duplicates are historical and the guard is NOT changed by this
correction (append-only).

**UPDATE 2026-12-25 (M9 corrective Phase 2b S1 stage-1):** the owner
chose S1 (progress v1.0.30 decision 1) and STAGE 1 (669 → 1,200, +531)
is DELIVERED by work/m9/07-coverage-stage1 — the table below is
refreshed with the measured post-stage-1 numbers; the original
PROPOSAL text is preserved below it. Stage 3 (+600) remains queued.
The "PROPOSAL ONLY — corpus was NOT expanded" status statement
applied to the analysis package at 481a21d; it no longer does.

Counting rule (plan §5 M9.3 + §3.3): each distinct logical case counted
ONCE regardless of flags/platforms/stages — QA-corrected caveat: true
per config, NOT across categories (the same AST tallied in two plan
categories is double-counted; distinct logical checks = 1,714 unique
ASTs, see QA CORRECTION above). Executed = target-executed corpus
records. Frozen-30 categories mapped onto the plan table
(division→integer arithmetic; conversion→conversions; addresses→pointers;
layout→structs/unions; sequencing→control flow; representation = M9.2
type-width rule, outside the 15-category table, counted separately).

| Plan category | Goal | Executed records | Gap |
|---|---:|---:|---:|
| Integer arithmetic | 250 | 188 (3 div + 13 + 57 + 54 + 61) | 62 |
| Signed/unsigned conversions | 250 | 188 (4 + 13 + 57 + 54 + 60) | 62 |
| Promotions | 150 | 113 (4 + 7 + 33 + 32 + 37) | 37 |
| Bitwise | 200 | 148 (9 + 41 + 46 + 52) | 52 |
| Shifts | 150 | 113 (3 + 9 + 31 + 33 + 37) | 37 |
| Pointers | 200 | 149 (5 addr + 10 + 40 + 44 + 50) | 51 |
| Arrays | 150 | 112 (7 + 33 + 34 + 38) | 38 |
| Structures/unions | 200 | 149 (3 layout + 9 + 41 + 45 + 51) | 51 |
| Bitfields | 150 | 112 (7 + 33 + 34 + 38) | 38 |
| Function pointers | 100 | 74 (5 + 20 + 23 + 26) | 26 |
| Variadic calls | 100 | 74 (5 + 20 + 23 + 26) | 26 |
| Recursion and stack | 100 | 74 (5 + 20 + 23 + 26) | 26 |
| Control flow | 150 | 114 (2 seq + 9 + 36 + 31 + 36) | 36 |
| Volatile access | 100 | 74 (4 + 21 + 23 + 26) | 26 |
| Initialisation | 150 | 113 (8 + 37 + 32 + 36) | 37 |
| (representation — M9.2 rule) | — | 5 | n/a |
| **Total (plan categories)** | **2,400** | **1,795** | **605** |

Breakdowns are frozen-30-mapped + stage-150 + stage-600 + stage-1200 +
stage-1800 executed contributions. Stage-1200 includes 14 historical-slack
re-executions (arith wider-width 9 + recursion trailing 5; the other 517
are S1-generated). Stage-1800 is all S2-generated (600; no slack
re-execution at stage 2). Per-category figures are RECORD counts
(incl. the 24 within-category duplicate records and cross-category
shared records); the total 1,795 is a record count — distinct logical
checks = 1,714 unique AST signatures (QA CORRECTION above).

Corpus total: 1,800 executed of 1,819 records (the 5 representation
cases are additional evaluator-rule coverage outside the plan table).
19 non-executed records = 18 exclusion-validation cases (AE/VE/SHE/PTE
classes, asserted at generation) + S5 evaluator-only.

Complementary coverage that does NOT count toward the 2,400 (distinct
evidence classes per §3.3): exhaustive sweeps (1,024 unary values FNV +
196,608 exact pair tuples × 2 configs), random-generated pilot 100 +
scale 1,000 (M9.4 track), 12-config opt-level matrix on corpus150.

### Staged-delivery options (owner decision required)

Measured cost basis: run-corpus600 full matrix (6 configs × 4 batches ×
669 = 4,014 comparisons) ≈ 41 s; ≈ 10 ms/comparison; batch images
≤200 cases stay under the 23,552 B payload budget (measured 4.4-19.4 KB);
per-batch build+run ≈ 1.5 s; gen_corpus.py builders are deterministic and
append-only (stage-150 prefixes frozen).

| Option | Path | New cases | Batches | Full-matrix runtime | Effort |
|---|---|---:|---:|---:|---|
| S1 (recommended) | 669 → 1,200 → 1,800 → 2,400, three packages proportional to the per-category gaps above | +531, +600, +600 | 6 → 9 → 12 | ~75 s → ~110 s → ~150 s | ~1 implementer package per stage (builder extension + fixture regen + batch re-plan + regression rerun); precedent: #24 delivered +640 in one package |
| S2 | single package 669 → 2,400 | +1,731 | 12 | ~150 s | 1 large package (~2.7× the #24 scope) — higher review risk, contradicts the recorded director-narrowing precedent |
| Final promotion gate (any option) | 12-config matrix (O0/O1/O2/O3/Os/Oz × flto/nolto) over the full corpus | 0 | 12 × 2 levels | 28,800 observations ≈ 300 s | run-optlevels extension; satisfies the plan's "12 valid configurations / 28,800" ceiling |

Recommendation: **S1** — three bounded stages, each independently
reviewable and regression-gated; the 12-config promotion gate runs once
at the end. Owner decides: stage path (S1/S2), per-stage proportionality,
and whether the 12-config gate is mandatory at promotion.

## Appendix 2 — mixed-optimisation ABI qualification: M2 evidence vs M9 gaps

**PROPOSAL ONLY — tests/m2/ is read-only for this package; no
implementation before owner scope approval.**

### What existing M2 evidence establishes (verified against the fixtures)

| Probe | Convention established | Source |
|---|---|---|
| I01 | C→asm, 2 scalar args (A, X), hand-written asm TU | interop-asm.S asm_add2 |
| I02 | asm→C, 1 scalar arg (A) | asm_call_c2 → c_mul2 |
| I03 | 3-arg convention incl. the __rc2 slot, BOTH directions | asm_sum3 / asm_call_c3 |
| I04 | multi-TU externs: function + initialised data across TUs | interop-tu2.c (-Os TU) |
| I05 | ≤4 B aggregate BY VALUE C→asm: register-pool scalarization (A/X/__rc2/__rc3, packed offsets 0..3) | asm_agg4 |
| I06 | ≤4 B aggregate RETURN asm→C: same pool; asm reads field at packed offset 3 | asm_read_mk4 ← c_mk4 |
| I07 | pointer argument RS1=__rc2/__rc3, asm→C; asm builds struct on the HARDWARE stack (PHA×4 above SP, balanced); C reads fields at packed offsets | asm_agg4p ← c_agg4p |
| I08 | ≥5 B return via IMPLICIT HIDDEN sret pointer (callee returns void); asm caller allocates on the SOFTWARE stack (SWSP -=8/+8, RS0 callee-saved intact) and reads field at offset 7 | asm_sret8 ← c_mk8 |
| I09 | ≥5 B aggregate BY VALUE C→asm lowered to caller-managed memory + RS1 pointer | asm_agg8 |
| image | mixed -O0/-O2/-Os TUs + hand-written asm TU, ALL -fno-lto -c; NMOS allowlist scan + NOP-encoding check; DFS packaging + beebjit run | run-m2-agg.sh |

Evidence: artifacts/m2/m2-agg-summary-3.txt (RUNNER VERDICT: PASS,
I01-I09 byte-exact); ABI.md §1 aggregate row [M] + §3 residual resolved.

### Gap list — what M9 must ADD (plan §5 M9.3 line 316)

| # | Gap | Why M2 evidence is insufficient |
|---|---|---|
| A1 | C→asm sret direction (C calls an asm function returning a ≥5 B struct; hidden pointer staged by the C caller) | I08 covers asm-caller/sret only; the C-caller side of sret is unprobed at the asm boundary |
| A2 | asm→C by-value ≥5 B (asm caller stages a struct by value, C callee receives it) | I07 is the pointer-argument variant; the by-value lowering on the asm-caller side is unprobed |
| A3 | spill arguments (i8 args beyond the pool → stack; >7 pointers → stack overflow) | I03 is 3 args; the stack-overflow path is never exercised |
| A4 | function pointers as arguments AND returns across the boundary (by-value/return) | layout.c proves __call_indir within C; no asm-boundary function-pointer probe exists |
| A5 | volatile effects across the boundary (asm writes a C volatile; C writes an asm-visible volatile; ordering) | no probe |
| A6 | caller/callee saved-register preservation probes (A/X/Y + __rc2..__rc19 clobbered as documented; __rc0/__rc1 + __rc20..__rc31 + RS0 preserved; D flag callee-saved) | I01-I09 verify RESULT values only; the preservation contract itself is never asserted across calls |
| A7 | hardware-SP restoration asserted by value (SP at rts == SP at entry), not just PHA/PLA net-zero by construction | I07 is balanced by construction; no SP-value assertion |
| A8 | single-pass LTO vs mixed-object comparison (same sources compiled -flto whole-program vs mixed -O0/-O2/-Os objects; behaviour must agree) | everything is -fno-lto -c; the plan explicitly requires the LTO comparison |
| A9 | deliberately defective asm caller in a disposable fixture proving ABI-preservation-failure DETECTION (e.g. clobber a callee-saved register / unbalance the stack → harness must FAIL for the intended reason) | plan-required negative control; no such fixture exists |
| A10 | cross-TU wide-value (i16/i32) arguments: ABI §1 records NO fixed table (context-dependent) — M9 should at least pin C↔C wide-arg behaviour across separately compiled TUs at mixed opt levels, and record the asm-side consumer rule ("never hand-write wide-value argument passing") as a tested contract boundary | all interop signatures are u8; wide values only appear inside single-image corpus cases |

### Implementation plan (estimate — owner approves scope first)

1. **Package P1 (extend tests/m2/interop-*, new runner run-m2-m9-abi.sh):**
   probes for A1-A7 + A10 (I10-I1x series; new .S routines + C companions;
   per-TU listings as the measured-convention basis, ADR 0003 pattern;
   SP-value assertion via TSX before/after; defective-caller fixture
   A9 kept DISPOSABLE — never committed as a passing fixture).
   Estimate: 1 implementer package (fixture design is the bulk; the
   A-clobber lesson class in interop-asm.S comments is the known risk).
2. **Package P2 (LTO comparison + negative detection + regression):**
   A8 runner (same corpus subset whole-program -flto vs mixed objects,
   frame-compare), A9 detection leg (fail-closed, intended-diagnostic
   assertion, exec-validate discipline), wire into the qual evidence
   contract (obs schema + replay). Estimate: 1 implementer package.
3. Runtime cost: beebjit runs ~60 s timeout class per image (M2 pattern);
   P1 ≈ 6-8 images, P2 ≈ 3-4 images — bounded, standalone runners
   (no new M3 leg without director decision).

## Appendix 3 — omissions review (scan of every remaining M9 requirement)

| # | Omission / open item | Detail | Owner |
|---|---|---|---|
| O-1 | Hardware-trace oracle (M9.2 "separate oracles for … hardware traces") | py65 step traces never retained as evidence class; CPU runs compare output frames only. Low risk (frame-level verification is exact) but the plan names it | implementer (small: adapter trace-capture option) or director accepts as scoped-out with reason |
| O-2 | docs/lib-inventory.md stale entries (console-input GAP + strncat DEVIATION rows) | verified stale by coverage-index.md §3; fix belongs to the docs owner (director/researcher tree) — still unfixed at 481a21d | director |
| O-3 | Full qualification-matrix rerun on the post-Fix-B/C tree | the Fix-B refactor touched all nine runners; since then only regression legs, the dynamic family audit and the run-random pilot were re-executed. Required before any promotion candidate (G1) | implementer/director (promotion prerequisite) |
| O-4 | Regression-suite M3 wiring (Phase 3) | F01-F05 regressions remain unwired from run-m3-suite.sh — documented-only protection; recorded pending since Phase 1 | director (Phase 3 package) |
| O-5 | Real-machine (level R) qualification | never run; recorded as owner route (ADR 0010 labelling) — honest outstanding item, NOT a defect | owner |
| O-6 | Csmith/GCC/LLVM vendoring | owner decision KEEP OUT (a550d44); review on record | closed (owner decision) |
| O-7 | Nightly 100k qualification schedule | owner decision ON-DEMAND (a550d44); capability measured (~87 checks/s, quota-bounded) | closed (owner decision) |

## Reproduction of this matrix's claims (spot checks)

```sh
python3 -c "import json;d=json.load(open('tests/qual/corpus600.json'));print(len(d['cases']),sum(1 for c in d['cases'] if c.get('executed')))"   # 1819 1800
python3 -c "import json;d=json.load(open('tests/qual/corpus600.json'));print(len({repr(tuple(c['ast'])) for c in d['cases'] if c.get('executed')}))"   # 1714 unique ASTs
grep -n "I0[5-9]" tests/m2/interop-main.c | head   # aggregate probes I05-I09
grep -n "RUNNER VERDICT" artifacts/m2/m2-agg-summary-3.txt
git log --oneline milestone/m9 | head -30           # PR/revision key
```