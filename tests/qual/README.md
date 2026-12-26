# tests/qual/ — M9 language qualification suite (Appendix A pilot)

One-command CPU regression for the three target-width expressions, plus a
SEPARATE machine route. Contract: BEEBCC-Development-Plan.md §3 (evidence),
§5 M9, Appendix A (pilot). This suite does NOT change the compiler — the
plan's payload figures are the prototype's observations; the live tree is
authoritative (cross-checked below: exact match).

## Files

| File | Role |
|---|---|
| fixtures/widths.c | the Appendix A fixture VERBATIM (3 volatile expressions, oswrch hex emission, frame `Q117000000100!` — 14 ASCII bytes, no trailing newline; return through the documented exit path) |
| oracle.py | INDEPENDENT target-width reference — hand-derived expected stream OUTSIDE the program under test (derivation comments per case; `--json`/`--frame`/`--case NAME`/`--version`) |
| adapter-py65.py | CPU adapter: py65 1.2.0 NMOS MPU, bounded 64 KiB memory, image at &1900, PC=&1900, A captured on entry to &FFEE (OSWRCH) + simulated RTS (pop saved word +1), stop at `__after_main` (runner reads it from the ELF with the pinned llvm-nm, exactly-one asserted); BRK / illegal opcode / unrecognised MOS call / vector fetch / step exhaustion = explicit FAILURE |
| compare.py | frame comparator — pre-declared diagnostics (below) |
| obs.py | observation-record writer (§3.3 fields; one record per case × configuration) |
| replay-check.py | clean-replay stable-field differ — VALIDATES evidence before comparing (M9-F05 fix: empty/whitespace streams, missing mandatory fields (21-field codified set), invalid types, unsupported schemas, duplicate (case,config), identity inconsistencies; M9-F07 fix: VERSIONED --manifest — v2 full execution scope (case×config membership/settings/batches/identities, both sides), v1 legacy labelled LEGACY-V1, three concepts reported separately, key-aligned (case,config) identity comparison; rc=2 pre-declared diagnostics) |
| summarize.py | summary + aggregate verdict (§3.4) |
| run-qual.sh | ONE-COMMAND CPU regression (6 configurations, 18 comparisons, 7 negative controls) |
| run-machine.sh | MACHINE route (level E) — SEPARATE evidence root + verdict, never conflated with CPU results |
| check-goldens.sh | §14.3 golden rebuild ×4 in isolated fresh dirs + AUTOMATIC 64-hex digest-length check (erratum guard) |
| coverage-index.md | M9.0 baseline + reuse inventory (result classes, existing runners/test IDs, stale entries, reproductions) |
| coverage-account.py | PR-C coverage accounting — dual counts (executed records vs distinct AST signatures), per-category primary allocation + gap table vs plan §5 M9.3, semantic-duplicate inspection (`--json` for regression pinning) |
| regression-coverage-accounting.sh | PR-C coverage-accounting regression — 11 legs (G1/G2/C1 controls; N1-N5 guard behaviour incl. state preservation; M1/M2 mutation legs; C2 accounting-tamper leg). RED at base 36fd5ec on N1/M1/M2 by design |

## M9.2 — target-width evaluator + frozen corpus (work/m9/02-evaluator)

Additional files (the M9.1 pilot files above are PRESERVED unchanged —
extend, don't replace):

| File | Role |
|---|---|
| evaluator.py | INDEPENDENT target-width typed-operation evaluator (plan §5 M9.2 rules table). Pipeline per expression: establish the C type (promotions + usual arithmetic conversions from the ACTUAL typedefs) → evaluate (exact integer math, NO host floating point) → destination conversion (unsigned: mod 2^N; signed out-of-range: LEDGER, never guessed). `--self-test` (rule checks + 10-item acceptance deck + corpus cross-check), `--assert-target` (compile widths-assert.c with the pinned toolchain — refuse to run on divergence), `--frame` (expected target stream), `--json`, `--ledger`, `--case ID` |
| corpus30.json | FROZEN initial corpus v1 (2026-12-24): 30 records — 29 executed on target + 1 evaluator-only shift-rejection (S5). Each record: id, category, expr_c, typed AST, result TYPE, exact VALUE, producing RULE. `abi_facts` = measured packed-ABI layout facts (separate oracle class); `ledger_cases` = 6 impl-defined/UB exclusions |
| fixtures/widths-assert.c | target width/signedness assertion fixture (compiled with mos-bbc-clang at evaluator startup; negative control verified: a wrong width fails compilation) |
| fixtures/corpus30.c | THE PROGRAM UNDER TEST — 29 cases, volatile operands, `E` + per-case hex (width = result-type width) + `!`; expected values live OUTSIDE (evaluator over corpus30.json) |
| compare-eval.py | corpus frame comparator — pre-declared `EVAL-DIAG` diagnostics; expected-side length checked against the CANONICAL frame length (M9.1 QA D-MED discipline) |
| obs-eval.py | schema-2 observation writer (§3.3 fields; per-case type/value/rule; schema != 2 rejected) |
| replay-check-eval.py | schema-2 clean-replay stable-field differ (schema 1 rejected — the M9.1 checker's field list does not apply; M9-F05 fix: same pre-comparison evidence validation as replay-check.py, 30-field codified set = 29 stable + seed; M9-F07 fix: versioned manifest v2 scope validation + three-concept reporting + key-aligned identity comparison; PR-J: field-level encoding/counter/frame checks + optional `--corpus` oracle binding — requires --manifest — same discipline as replay-check.py) |
| summarize-eval.py | summary + `QUAL-EVAL VERDICT:` line (§3.4; schema 2 only; PR-J: optional `--corpus` oracle/corpus binding — without it the semantic binding is explicitly NOT verified and the summary says so) |
| run-qual-eval.sh | ONE-COMMAND corpus CPU regression — startup gates (target-assert / self-test / ledger sanity, fail-closed) + 6 configurations × 29 cases = 174 comparisons + 7 negative controls + replay |
| run-host-divergence.sh | HOST C divergence demonstration (level H, SEPARATE verdict): 3 DIVERGENT + 2 UB-TARGET + 2 AGREE — documents the compatible-subset boundary |
| impl-defined-ledger.md | dated implementation-defined/UB ledger (LD1–LD6; open pending contract fix) |

M9.2 rules coverage (rule → implementation → check): Representation
(TYPES/CType + widths-assert.c startup gate), Integer promotions
(promote() — uint8_t→int, uint16_t stays 16-bit unsigned), Mixed
operands (usual_arith() — equal AND unequal rank incl. 32-bit long with
16-bit unsigned; cases P2/P3/P4), Conversion (convert() — mod 2^N
unsigned; signed out-of-range → ledger LD1/LD3), Division (trunc_div()
toward zero, integer-only; remainder = a − q×b; zero divisor +
unrepresentable quotient rejected — D1/D2/D3, LD6), Shifts (operands
promoted separately; 0 ≤ count < promoted width; invalid signed left
shifts rejected; negative signed right shift → ledger LD2 — S1/S3/S4/S5),
Sequencing (short-circuit with observable counter vside — Q1/Q2; comma
sequence point in self-test), Addresses (offsets in one live array,
one-past, function-pointer call, null test — A1..A5; pointers modelled
as (object, offset) pairs, host addresses NEVER computed), Layout
(packed ABI facts from corpus abi_facts, measured — L1/L2/L3; padding
NOT compared).

Reproduction (M9.2):

```sh
python3 tests/qual/evaluator.py --self-test     # rules + deck + corpus
python3 tests/qual/evaluator.py --assert-target # pinned-toolchain widths
sh tests/qual/run-qual-eval.sh                  # CPU matrix: 0/1/3
sh tests/qual/run-qual-eval.sh --replay-of artifacts/qual-eval/<run>
sh tests/qual/run-host-divergence.sh            # host-vs-target demo (level H)
```

Suite leg: `qual-eval` in tests/m3/legs.conf (env QUAL_EVAL_EV/
QUAL_EVAL_BUILD; leg count 37 → 38).

## M9.3a — corpus widening to 150 (work/m9/03-corpus-abi)

Stage-150 scope ONLY (director narrowing; the 600-record corpus, the
exhaustive sweeps and the optimisation-level matrix are DEFERRED to
M9.3a-ii as standalone runners — see tests/m3/README.md):

| File | Role |
|---|---|
| gen_corpus.py | DETERMINISTIC corpus generator (v1): frozen 30 verbatim (stable IDs) + 120 widened records; ONE source per case (typed AST → expr_c printer + fixture emitter, so AST↔C-text divergence is structurally excluded); expected type/value computed by evaluator.py at generation; unexpected Reject/Ledger = hard error. No timestamps/randomness — byte-stable output. |
| corpus150.json | Corpus schema v2 (`corpus_version: "2"`, per-record `stage`; the evaluator's version gate rejects unknown versions — §3.2): frozen 30 (29 executed + S5 evaluator-only) + 120 new = 150 records (149 executed). abi_facts extended with MEASURED packed layouts (struct_P 3/a@0/b@1, struct_N 5/p@0/c@3, union_U 2, BF2 1, BF3 2, BF4 1 — probe 2026-12-25) + ftypes; ledger LD1–LD6 unchanged. |
| fixtures/corpus150.c | GENERATED program under test (150 cases; volatile operands; uint32_t loop counters with explicit termination — never a wrapping uint8_t loop). Payload measured 8.7–11.5 KB vs ~23 KB budget — single image, no batch split. |
| evaluator.py (v2) | New rules, each with a self-test check: conditional operator (v2: pure-branch type rule + short-circuit — SUPERSEDED by the M9-F06 fix, see below: v2.2 establishes BOTH operand types by PURE type analysis, never executes an unselected branch), counted loops, switch fall-through/break/default, params + recursion (defined depth), varargs (C99 6.5.2.2 default promotions; repeated va_start re-reads), structs by value (param/return/compound literal), unions (same-member round-trips), funcptr tables, BSS/pointer-BSS statics, enum constants as int. corpus30 frame byte-identical after the extension; `--corpus PATH` on all modes. |
| run-corpus.sh | Leg runner: corpus150 × 3 bounded configs (O0-flto/O2-noflto/Os-noflto) = 447 comparisons + 7 NCs + replay; `QUAL-CORPUS VERDICT:`; env QUAL_CORPUS_EV/QUAL_CORPUS_BUILD. |

Category coverage vs the plan table (stage-150 new counts; the 600
column is M9.3a-ii): integer arithmetic 13, conversions 13, promotions
7, bitwise 9, shifts 9, pointers 10, arrays 7, structs/unions 9,
bitfields 7, function pointers 5, variadic calls 5, recursion/stack 5,
control flow 9, volatile access 4, initialisation 8 (= 120; + frozen
30 = 150). Mandatory boundaries exercised per category (0/±1/min/max,
carry/borrow across bytes, 7F/80/FF/100/7FFF/8000/FFFF/10000, widening/
narrowing, shift counts 0/1/7/8/width−1 + exclusions, one-past, switch
density/fall-through, nested loops, BSS/designated init, …).

Deferred (M9.3a-ii): corpus600 (600-column counts in gen_corpus.py
CATEGORY_PLAN are documentation), exhaustive unary 256 sweeps +
65,536-pair sweeps + independent aggregator cross-check, -O1/-O3/-Oz
qualification (measure-then-qualify), mixed-TU ABI coverage.

Reproduction (M9.3a):

```sh
python3 tests/qual/gen_corpus.py --check        # stage-150 counts + validation
python3 tests/qual/gen_corpus.py                # write corpus150.json + fixture
python3 tests/qual/evaluator.py --corpus tests/qual/corpus150.json --self-test
sh tests/qual/run-corpus.sh                     # leg matrix: 0/1/3
sh tests/qual/run-corpus.sh --replay-of artifacts/qual-corpus/<run>
```

Suite leg: `qual-corpus` in tests/m3/legs.conf (leg count 38 → 39).

## M9.3a-ii — corpus600 + exhaustive sweeps + optimisation levels (work/m9/03a2-corpus600)

The deferred remainder of M9.3a, delivered as STANDALONE runners
(NO new suite leg — the M9.3a-i precedent: legs stay bounded; the
full-600 sweep, the sweeps and the opt-level matrix are standalone,
tests/m3/legs.conf untouched).

| File | Role |
|---|---|
| gen_corpus.py (v1 ext) | Builders filled to the FULL CATEGORY_PLAN counts (+151 executed). `--out DIR` HONOURED (D2 fix); unknown args = hard error. `build_records600()`: frozen 30 + first-n600 executed per category + ALL exclusion-validation cases (stage "600", `excl_class`, IDs AE01-style; class asserted at generation). Batch map in the JSON (`batches`). |
| corpus600.json | Schema v2: **688 records = frozen 30 + 640 new executed + 18 exclusion-validation; 669 executed**. Per-category n600 column: arith 70, conv 70, prom 40, bitwise 50, shifts 40, ptrs 50, arrays 40, structs 50, bitfields 40, fptrs 25, varargs 25, recursion 25, control 45, volatile 25, init 45. **ERRATUM**: that column sums to 640, not the "570" total the M9.3a-i docstring/brief quote — the per-category counts are authoritative (docstring erratum note in gen_corpus.py). |
| fixtures/corpus600.c | Single-image program under test (669 cases). MEASURED: overflows the region by **18,571 B** (~43.9 KB vs the 23,552 B budget) — the driver refuses loudly. Kept as the measurement artifact. |
| fixtures/corpus600-b1..b4.c | BATCH SPLIT (≤200 cases/batch; 200/200/200/69). Measured payloads (O0-flto/Os-noflto): b1 10,813/15,525; b2 11,312/15,264; b3 19,394/15,866; b4 4,405/6,029 B — all under budget (max margin ~4 KB). |
| evaluator.py (D3) | Gate rejections/escapes surface as clean pre-declared diagnostics (`EVAL-DIAG: GATE-REJECT/CORPUS-IO/REJECT/LEDGER`, exit 1) — never raw tracebacks. Self-test cross-check honours `excl_class`. |
| run-corpus600.sh | FULL runner: 6 configs (O0/O2/Os × flto/nolto) × 4 batches × 669 executed = **4014 comparisons**; frames concatenated per batch (E/! stripped, global E/! wrapped) vs the canonical evaluator frame; obs-eval.py `--batches`; NC 7/7; replay via --replay-of. `QUAL-CORPUS600 VERDICT:` exit 0/1/3. |
| fixtures/sweep-unary.c | Exhaustive unary sweep: 4 ops (~, -, +, !) × 256 values; per-op u32 FNV-1a checksums; uint32 counters (never a wrapping uint8_t loop); frame `U`+32hex+`!`. (Per-value FNV is not a positional accumulator — every value folds into the hash state; not affected by M9-F01.) |
| fixtures/sweep-pairs.c | 65,536-pair sweep: ops +, *, & (**\* widened u16×u16** — 255×255=65025 is int16 UB, the plan's mandated widened alternative); **M9 corrective FIX-A (v1.0.27): EXACT TUPLE-BY-TUPLE verification is the ONLY pairs mode** — `-DPAIRS_TUPLE_OP=1\|2\|3` (default 1='+'), frame `T`+65536×4hex+`!`; the lossy shift-1 checksum accumulator (224-position dead window per row) is REMOVED. Every result contributes to verification by construction. |
| sweep-oracle.py | STANDALONE aggregator (NO evaluator import); pairs = independent tuple-stream re-derivation from C/target semantics (u8→int promotion; widened u16×u16; exact +/&); unary = FNV-1a; FNV-1a KATs + detector controls (nibble flip, compensating tuple swap, duplication, truncation, malformed hex) in --self-test; `--observed-file` for the 262 KB tuple frame (exceeds ARG_MAX). The former pairs checksum spec (mirrored from the fixture) is REMOVED (M9-F01). |
| run-sweeps.sh | O0/O2 -fno-lto; unary (FNV checksums) + pairs ×3 ops EXACT tuple streams per config; oracle compare; adapter rc/status consumed (fail-closed, §3.1 — F02 discipline pulled in with the F01 redesign); NC 3/3 (nibble flip, compensating tuple swap, truncation); checks=8 (2 configs × (1 unary + 3 tuple)); `SWEEPS VERDICT:` exit 0/1/3. |
| run-optlevels.sh | corpus150 × {O0,O1,O2,O3,Os,Oz} × {flto,nolto} = 12 configs; requested vs effective flags parsed from build.log (obs-eval.effective_flags — single source); SILENT-OVERRIDE → FAIL; -c route check (driver auto-adds -fno-lto, beebcc.py ~L1711); actual link route recorded; `OPTLEVELS VERDICT:`. |

Measured results (2026-12-25, py65 CPU adapter, level C):

- **run-corpus600.sh**: QUAL-CORPUS600 VERDICT: PASS — 4014/4014, NC 7/7,
  replay IDENTICAL (4014 × 29 stable fields), ~41 s/run.
- **run-sweeps.sh**: SWEEPS VERDICT: PASS — 4/4 comparisons (unary+pairs
  × O0/O2), NC 3/3, ~73 s. Step costs (limits carry ≥30% headroom):
  unary O0 2.68M / O2 1.83M; pairs O0 72.26M / O2 20.38M; tuple O0
  59,997,640.
- **run-optlevels.sh**: OPTLEVELS VERDICT: PASS — 12/12 configs correct
  (frame 594 B on every config), no silent override, -c route verified,
  NC 3/3, ~19 s. Payloads: O0-flto 8,442 / O0-nolto 8,729 / O1 11,554
  (both) / O2-flto 9,839 / O2-nolto 9,834 / O3-flto 9,849 / O3-nolto
  9,844 / Os 11,454 (both) / Oz 7,439 (both) B. -O1/-O3/-Oz
  SEMANTICS qualified on corpus150 (measure-then-qualify per §10).
- **O2 perf finding (M10 note, NOT a correctness issue)**: per-pair FNV
  hashing made O2 codegen pathological (>250M steps vs O0 ~95M —
  inlined zero-page-heavy loop); the shift-1 accumulator design flipped
  it (O2 20.4M < O0 72.3M). 32-bit shifts are the NMOS cost driver
  (~400 instrs per FNV round; ×16777619 decomposed to shift-adds,
  identity verified).
- Regressions green: run-qual.sh 18/18 + NC 7/7; run-qual-eval.sh
  174/174 + NC 7/7; run-corpus.sh 447/447 + NC 7/7. corpus150.json +
  fixtures/corpus150.c byte-identical after the widening (append-only
  builders; stage-150 prefixes frozen).

Reproduction (M9.3a-ii):

```sh
python3 tests/qual/gen_corpus.py --check        # 150 + 600 counts + batch plan
python3 tests/qual/gen_corpus.py                # corpus150 + corpus600 + fixtures
python3 tests/qual/evaluator.py --corpus tests/qual/corpus600.json --self-test
python3 tests/qual/sweep-oracle.py --self-test  # independence + detector controls
sh tests/qual/run-corpus600.sh                  # 6 configs x 4 batches: 0/1/3
sh tests/qual/run-corpus600.sh --replay-of artifacts/qual-corpus600/<run>
sh tests/qual/run-sweeps.sh                     # O0/O2 sweeps: 0/1/3
sh tests/qual/run-optlevels.sh                  # 12-config matrix: 0/1/3
```

Evidence: `artifacts/qual-corpus600/<run>/`, `artifacts/qual-sweeps/<run>/`,
`artifacts/qual-optlevels/<run>/` (observations/frames/controls/routes +
summary; stable copies `<name>-summary.txt`). Batch-split measurement
artifact: single-image overflow recorded in the run log (18,571 B).

## M9 corrective Phase 2b — S1 coverage stage 1: 669 → 1,200 (work/m9/07-coverage-stage1)

Owner-approved S1 path (progress v1.0.30 decision 1: 669→1,200→1,800→2,400,
three bounded stages). This package = STAGE 1 (+531 executed cases). NO
compiler changes; the M9.3a-ii runners/evidence are preserved (extend,
don't replace).

| File | Role |
|---|---|
| gen_corpus.py (v1 ext) | APPEND-ONLY widening to stage "1200": every frozen-30 / stage-150 / stage-600 record preserved VERBATIM (stable IDs, stages, ASTs, types, values — verified: 688 historical records, 0 field diffs); +531 stage-'1200' records. CATEGORY_PLAN gains the n1200 column; `build_records1200()` via the shared `_build_stage_records()`. Two categories carry historical SLACK (builder-executed cases beyond the stage-600 slice, never executed in any stage: arith 9 wider-width pairs, recursion 5 trailing paths — `STAGE1200_BASELINE`): the stage-1200 slice re-executes that slack first (positional, append-only), then the S1 additions — composition: 517 S1-generated + 14 historical-slack = 531. New distinct-AST guard on S1 additions (per category, vs the whole baseline). BATCH_CASES 200 → 150 (MEASURED: O2-flto 200-case batch-1 overflowed by 890 B; 8 × 150 fits all 6 configs — max 20,994 B vs the 23,552 B budget, margin 2,558 B). |
| corpus600.json | Schema v2: **1,219 records = 669 historical (verbatim) + 531 stage-'1200'; 1,200 executed** + 19 exclusion-validation. Per-category n1200: arith 124, conv 124, prom 72, bitwise 96, shifts 73, ptrs 94, arrays 74, structs 95, bitfields 74, fptrs 48, varargs 48, recursion 48, control 76, volatile 48, init 77 (+ frozen 29 executed = 1,200). Batches: 8 × 150. |
| fixtures/corpus600-b1..b8.c | BATCH SPLIT at 150 cases/batch (positional chunks of the executed order — batches 1–8 all shifted vs the 600-stage layout because stage-1200 cases interleave per category; the frozen contract is the JSON records + the canonical evaluator frame, NOT batch positions). Measured payloads (8 batches × 6 configs, 2026-12-25): max 20,994 B (b1 O2-flto/noflto; margin 2,558 B); min 4,372 B (b6 O2-flto); every batch under the 23,552 B budget — driver/lld enforce the real fit loudly. |
| fixtures/corpus600.c | Single-image program under test (1,200 cases) — measurement artifact; overflows the region (as at 669); the batch split is what runs. |
| corpus150.json / fixtures/corpus150.c / fixtures/corpus30.c | BYTE-IDENTICAL after the widening (git-verified; append-only builders + frozen corpus30 input untouched). |

Category coverage vs the plan table after stage 1 (executed RECORDS per
plan category — NOT distinct logical checks; see the stage-2
QA-corrected accounting): integer arithmetic 127/250, conversions 128/250, promotions
76/150, bitwise 96/200, shifts 76/150, pointers 99/200, arrays 74/150,
structs/unions 98/200, bitfields 74/150, function pointers 48/100,
variadic 48/100, recursion 48/100, control flow 78/150, volatile 48/100,
initialisation 77/150 (= 1,195 plan-category + 5 representation = 1,200
executed). Mandatory boundaries per category respected (0/±1/min/max,
carry/borrow across bytes, 7F/80·FF/100·7FFF/8000·FFFF/10000 families,
shift counts 0/1/7/8/width−1 + exclusions, one-past/const/callback,
neighbour preservation, signedness, zero-width separators, defined depth,
short-circuit observability, BSS/lifetime ordering). Ledger discipline:
no new exclusion classes; every signed out-of-range/UB shape stays
excluded (LD1–LD6 boundary, never guessed); reject-reason histogram
unchanged (the S1 additions were authored to be oracle-valid — the
generator hard-errors on any unexpected Reject/Ledger).

Measured results (2026-12-25, py65 CPU adapter, level C):

- **run-corpus600.sh**: QUAL-CORPUS600 VERDICT: PASS — **7200/7200**
  comparisons (6 configs × 8 batches × 1,200 executed), NC 7/7,
  replay IDENTICAL (7200 × 30 stable fields), ~91 s/run.
- **Determinism**: two regenerations byte-identical (whole tree) +
  in-tree match; no provenance in identity (generator v1 kept; the
  stage field carries the widening, F03 discipline).
- **Append-only proof**: 688 historical records 0 field diffs;
  corpus150/corpus30 fixtures byte-identical; stage counts
  frozen30 30 / 150 120 / 600 538 / 1200 531.
- **Regressions green**: run-qual-eval.sh 174/174 + NC 7/7;
  run-corpus.sh 447/447 + NC 7/7; evaluator self-test PASS (corpus
  cross-check over all 1,219 records incl. 18 excl-class assertions).
- **First-attempt FAIL preserved** (run 20261225T171415Z-71513):
  S1 draft wrote bss1/bss2 in the volatile category (broke the later
  IN001/002/017/018 zero-init expectations: observed 0x12/0x09/0x13/0x3F)
  AND the O2 200-case batch overflowed by 890 B. Both fixed
  (read-only BSS in VO; 150-case batches) — failing evidence retained.

Reproduction (S1 stage-1):

```sh
python3 tests/qual/gen_corpus.py --check        # 150 + 600 + 1200 counts + batch plan
python3 tests/qual/gen_corpus.py                # regenerate corpus600 + fixtures
python3 tests/qual/evaluator.py --corpus tests/qual/corpus600.json --self-test
sh tests/qual/run-corpus600.sh                  # 6 configs x 8 batches: 0/1/3
sh tests/qual/run-corpus600.sh --replay-of artifacts/qual-corpus600/<run>
```

Evidence: `artifacts/qual-corpus600/<run>/` (PASS run
20261225T171707Z-84316; FAIL run 20261225T171415Z-71513 preserved);
batch payload measurements: `build/qual-corpus600-measure/<ts>/payloads.txt`.

## M9 corrective Phase 2b — S1 coverage stage 2 + evaluator `!` fix: 1,200 → 1,800 (work/m9/09-coverage-stage2)

Owner-approved S1 path continued (stage 2 = +600 executed). This package
also fixes the DISCOVERED evaluator defect (final-report item 8). NO
compiler changes; append-only discipline preserved (frozen + stage-150/
600/1200 records verbatim, stable IDs).

| File | Role |
|---|---|
| evaluator.py (v2 → **v2.1**) | **`!` C99 fix**: `un "!"` was C99-INVERTED (`!x` returned 1 iff x was NONzero; C99 6.5.3.3: `!x` = 1 iff x == 0). LATENT — zero corpus exercise pre-stage-2 (sweep-oracle.py:84 had its own correct oracle). Fixed: `1 if v == 0 else 0`; the None case is resolved DELIBERATELY — **Reject**, never silently read as 0 (None is otherwise UNREACHABLE for scalar operands: BSS statics resolve at var-read, call returns coerce None→0, unions initialised; only a nulllit pointer operand reaches it — outside corpus scope, null tests use ==/!=). NEW self-test rule (5 checks incl. the nulllit Reject) — the gap that let the defect survive. EVALUATOR_VERSION 2 → 2.1. |
| gen_corpus.py (v1 ext) | APPEND-ONLY widening to stage "1800": every frozen-30 / stage-150 / stage-600 / stage-1200 record preserved VERBATIM (verified: 1,219 historical records, 0 field diffs); +600 stage-'1800' records (all S2-generated; largest-remainder allocation over the refreshed Appendix-1 gaps). CATEGORY_PLAN gains the n1800 column; `build_records1800()` via the generalized `_build_stage_records(stage_num)`. Distinct-AST guard on stage-1800 additions (per category, vs the whole baseline; PER-CATEGORY ONLY — a cross-category duplicate passes --check, verified in-memory; Stage-3 item: global cross-category guard for new additions). **FOUR load-bearing `!` corpus cases** (CF077-CF080: `!0`=1, `!5`=0, `!0xFFFF`=0, `!0x0000`=1) — under the old inverted oracle their expected values flip and the matrix FAILs (differential proof below). BATCH_CASES 150 → **120** (MEASURED + matrix-verified — see below). |
| corpus600.json | Schema v2: **1,819 records = 669 historical (verbatim) + 531 stage-'1200' + 600 stage-'1800'; 1,800 executed** + 19 exclusion-validation. Per-category n1800: arith 185, conv 184, promo 109, bitwise 148, shifts 110, ptrs 144, arrays 112, structs 146, bitfields 112, fptrs 74, varargs 74, recursion 74, control 112, volatile 74, init 113 (+ frozen 29 executed = 1,800). Batches: 15 × 120. |
| fixtures/corpus600-b1..b15.c | BATCH SPLIT at 120 cases/batch (positional chunks of the executed order; the frozen contract is the JSON records + the canonical evaluator frame, NOT batch positions). Measured payloads (15 batches × 6 configs, 2026-12-25): max 18,038 B (b14 O0-flto; margin 5,514 B); every batch under the 23,552 B budget — driver/lld enforce the real fit loudly. |
| fixtures/corpus600.c | Single-image program under test (1,800 cases) — measurement artifact; overflows the region (as at 669/1200); the batch split is what runs. |
| corpus150.json / corpus30.json + fixtures | BYTE-IDENTICAL after the widening (git-verified; append-only builders + frozen corpus30 input untouched). |

**BATCH_CASES re-measurement (stage 2):** 150 MEASURED — batch-11
(control/volatile-dense slice, 112 control cases) OVERFLOWED O0-flto by
1,028 B (ld.lld region refusal; first measurement preserved). 130
MEASURED FIT (max 18,670 B) but FAILED the matrix (run
20261225T175004Z-191026, preserved; 48 comparisons = 8 cases × 6
configs — QA-corrected cause list): the stage-600 sn-dependent cases
ST049/ST050 (executed 1070/1071, no stmts — they read `sn` written by
earlier cases) were split across batches 8/9 at 130 — separate
programs, `sn` zero-initialised, observed 0000; the SAME run also
failed FP067 (negative-end loop: the uint32 counter printer makes
`i > -1` vacuous — observed 0000) and five varargs authoring errors
VC051/VC054/VC056/VC069/VC070 (uint8 actual > 255; int fixed-arg >
32767). **120** keeps the whole
sn dependency window (writers 1029..1047, readers 1070/1071) in ONE
program (batch 9 = executed 961..1080) and re-measured max 18,038 B
(b14 O0-flto; margin 5,514 B). Lesson recorded: batch splits must
preserve cross-case static dependency windows, not just payload fit.

**`!` differential proof (fix is load-bearing):** with the fixed
evaluator (v2.1) the four `!` cases expect (1, 0, 0, 1); an old-oracle
copy (inverted branch restored) expects the exact inverse (0, 1, 1, 0)
— 4/4 value flips, and the full expected frame differs at exactly the
4 `!` case hex positions (8,074 chars, 4 differ). The C compiler
implements C99 `!` correctly, so the observed target frame matches the
FIXED expectation: run-corpus600 PASS 10800/10800 (CF077-CF080 green).
Under the old oracle the same matrix would FAIL at those 4 positions.

Category coverage vs the plan table after stage 2 (executed RECORDS per
plan category — NOT distinct logical checks; see the QA-corrected
accounting below): integer arithmetic 188/250, conversions 188/250,
promotions 113/150, bitwise 148/200, shifts 113/150, pointers 149/200,
arrays 112/150, structs/unions 149/200, bitfields 112/150, function
pointers 74/100, variadic 74/100, recursion 74/100, control flow
114/150, volatile 74/100, initialisation 113/150 (= 1,795 plan-category
+ 5 representation = 1,800 executed). Mandatory boundaries respected
(0/±1/min/max, carry/borrow, 7F/80·FF/100·7FFF/8000·FFFF/10000
families, shift counts + exclusions, one-past/const/callback, neighbour
preservation, signedness, zero-width separators, defined depth,
short-circuit observability, BSS/lifetime ordering — the volatile S2
cases keep bss1/bss2 READ-ONLY per the stage-1 lesson). Ledger
discipline: no new exclusion classes; every signed out-of-range/UB shape
stays excluded (LD1–LD6 boundary, never guessed); reject-reason
histogram unchanged (the S2 additions were authored oracle-valid — the
generator hard-errors on any unexpected Reject/Ledger; five first-attempt
authoring errors were caught that way: negative-signed `<<`, 255×255 int
overflow, uint8 actual > 255, int fixed-arg > 32767, negative-end loop).

**Coverage accounting (QA-corrected 2026-12-25 — DISCLOSURE ONLY;
corpus/evaluator/matrix/generator unchanged):** the per-category figures
above are RECORD counts. Independent recount over corpus600.json (AST
signature = repr(tuple(ast)); reconciles with the QA recount): **1,800
executed records = 1,714 unique AST signatures** — 86 duplicate surplus =
62 cross-category + 24 within-category. Historical (base a9beefb, 1,200
executed): 61 = 37 cross + 24 within; the stage-2 contribution is +25,
ALL cross-category (the per-category distinct-AST guard held: 0 new
within-category duplicates). 25 cross-category signature groups touch
stage-2, covering 33 stage-2 records: 17 duplicate a historical signature
(all cross-category) + 8 signatures shared between two stage-2 records
across categories (16 records). The plan's "count a case once regardless
of flags/platforms" holds per config, NOT across categories; the
generator distinct-AST guard is PER-CATEGORY only (a synthetic
cross-category duplicate passes --check) — Stage-3 item: global
cross-category guard for new additions (existing duplicates are
historical; the guard is NOT changed by this correction).

Measured results (2026-12-25, py65 CPU adapter, level C):

- **run-corpus600.sh**: QUAL-CORPUS600 VERDICT: PASS — **10800/10800**
  comparisons (6 configs × 15 batches × 1,800 executed), NC 7/7,
  replay IDENTICAL (10800 × 30 stable fields).
- **First-attempt FAIL preserved** (run 20261225T175004Z-191026):
  48 failing comparisons (8 cases × 6 configs) — ST049/ST050 sn-window
  batch split + FP067 negative-end loop (uint32 counter printer makes
  `i > -1` vacuous) + five varargs authoring errors (uint8 actual > 255;
  int fixed-arg > 32767). All fixed (BATCH_CASES 120; loop end 0;
  uint8 actuals ≤ 255; int fixed args ≤ 32767) — failing evidence retained.
- **Determinism**: two --out regenerations byte-identical (whole tree) +
  in-tree match; no provenance in identity (generator v1 kept; the
  stage field carries the widening, F03 discipline).
- **Append-only proof**: 1,219 historical records 0 field diffs;
  corpus150/30 + fixtures byte-identical; stage counts
  frozen30 30 / 150 120 / 600 538 / 1200 531 / 1800 600.
- **Regressions green**: run-qual-eval.sh 174/174 + NC 7/7;
  run-corpus.sh 447/447 + NC 7/7; evaluator self-test PASS (corpus
  cross-check over all 1,819 records incl. 18 excl-class assertions
  + the 5 new `!` self-test checks); ledger 6/6; target-assert PASS.

Reproduction (S1 stage-2):

```sh
python3 tests/qual/gen_corpus.py --check        # 150 + 600 + 1200 + 1800 counts + batch plan
python3 tests/qual/gen_corpus.py                # regenerate corpus600 + fixtures
python3 tests/qual/evaluator.py --corpus tests/qual/corpus600.json --self-test
sh tests/qual/run-corpus600.sh                  # 6 configs x 15 batches: 0/1/3
sh tests/qual/run-corpus600.sh --replay-of artifacts/qual-corpus600/<run>
```

Evidence: `artifacts/qual-corpus600/<run>/` (PASS run
20261225T175557Z-206782; FAIL run 20261225T175004Z-191026 preserved);
batch payload measurements: `build/qual-corpus600-measure/20261225T175356Z/payloads.txt`.

## M9 corrective PR-C — coverage-accounting enforcement + Stage 3 readiness (work/m9/12-coverage-accounting, v1.0.35 -> 1.0.36)

OWNER DIRECTIVE (2026-12-26, Part 4, definitive): the S1 target is
**2,400 DISTINCT LOGICAL QUALIFICATION CHECKS** — NOT 2,400 executed
records. Stage 2 delivered 1,800 executed / **1,714 unique ASTs** / 86
duplicate surplus. Remaining: **AT LEAST 686 additional distinct
checks** before category-specific gaps. Preserving historical records
may mean >2,400 executed records at Stage 3 — acceptable and expected
(append-only). This package is MECHANISM + READINESS; it does NOT
expand the corpus (that is PR-D). No compiler changes.

### The defect PR-C corrects (test-first)

The distinct-AST guard in gen_corpus.py was PER-CATEGORY ONLY: a
synthetic cross-category duplicate injected as a NEW addition (control
flow, i=113 > frozen bound 112, AST = integer-arithmetic A001's
`wff + w01`) PASSED the stage-1800 builder at base 36fd5ec (--check
green) — QA stage-2 verification had confirmed the same gap. Evidence:
`build/qual-regression/prc-evidence/base-repro-36fd5ec.txt` (repro) +
`base-36fd5ec-regression/` (battery RED on N1/M1/M2, 8/11 controls
green). After the fix the same injection is REJECTED
(`after-fix-repro.txt`).

### Global duplicate detection (the mechanism)

* `GLOBAL_DISTINCT_GUARD` (gen_corpus.py): for every NEW addition —
  executed position i > `HIST_EXECUTED_MAX[cat]` (the frozen stage-1800
  bound, v1.0.35; PR-D must NOT edit it) — the canonical signature must
  differ from EVERY earlier record: frozen30, any category, any stage,
  exclusion records included. Cross-category OR within-category: hard
  error, owner disclosed in the diagnostic.
* HISTORICAL records are append-only and frozen: duplicates among them
  are baseline-exempt (never flagged) — the 86 surplus records stand.
* The per-category guard is UNCHANGED (it still fires first for
  within-category duplicates; regression leg N2).

### Canonicalisation rules (what the signature compares)

Canonical signature = `(AST structure, prelude, stmts, form)`, each as
compact JSON (`canon_sig()`). NOTHING semantically meaningful is
canonicalised away: operator, operand order (evaluation order of
non-commutative ops), type widths, signedness, cast positions, literal
values (boundaries), enum names, variable names/indices, statement
order, and the prelude (state) ALL participate. Consequences:

* Same AST + DIFFERENT prelude/stmts/form = a DIFFERENT logical check
  (state is meaningful — 12 historical groups exercise this, e.g. Q1/Q2
  short-circuit vs positive control, PR029/BF053 expr vs stmts side
  effect, VO013/VO025). The guard ACCEPTS such variants beyond the
  bound (leg N5); an AST-only guard would wrongly reject them.
* The signature is stable across builder-built ASTs and JSON-loaded
  records (same canonical form both ways).
* `cvar` is NOT part of the signature (it names the printed C variable
  only — it cannot change evaluation).
* LIMIT (honest): the guard is a MINIMUM, not proof of semantic
  diversity. Cosmetic variable renaming, redundant casts without
  meaningful coverage, and repeated constants with no new boundary
  behaviour CHANGE the signature but are NOT legitimate new checks —
  they are prohibited by owner directive and enforced by PR-D
  authoring review, not by the signature. The global guard catches
  exact canonical duplicates only.

### Counting policy (multi-category cases)

* A check counts ONCE toward the global distinct requirement — the
  unique-signature count is surplus-free by construction; an
  expression is NEVER counted twice toward the 2,400.
* PER-CATEGORY ALLOCATION uses a single PRIMARY category: the category
  of the FIRST record carrying the signature in corpus order (frozen30
  first, then plan order). Secondary memberships are DISCLOSED
  (coverage-account.py "2ndry" column), never allocated.
* The five historical representation cases (R1-R5, M9.2 type-width
  rule) sit OUTSIDE the 15-category plan table: reported SEPARATELY
  (5 records / 5 unique ASTs); included in the global 1,714 total per
  the owner framing 2,400 - 1,714 = 686.

### Dual counts (stage-1800, measured — never conflated)

| Figure | Value | Meaning |
|---|---:|---|
| executed records | 1,800 | plan categories 1,795 + representation 5 |
| unique AST signatures | 1,714 | owner-directive baseline: distinct logical checks (conservative MINIMUM) |
| canonical unique (AST+state) | 1,726 | state-sensitive refinement (+12 state-variant groups) |
| duplicate surplus | 86 | = 57 cross-category + 29 within-category (mapped-category, corpus-order owner rule) |
| remaining to target | >= 686 | 2,400 - 1,714; primary-allocation gaps sum to 691 (representation not allocated) |

QA reconciliation: the surplus split is convention-dependent — the
PINNED attribution (regression G2, mapped-category corpus-order owner
rule) computes 57 cross / 29 within; the QA stage-2 recount
(traceability Appendix 1) cites 62/24 under its own frozen-30
attribution. TOTALS are identical (86 surplus / 1,714 unique at
stage-1800 / 686 remaining then) — only the split convention differs.
The accounting rule is pinned in regression leg G2.

### Semantic-duplicate inspection (findings)

AST uniqueness is the MINIMUM, not proof of meaningful diversity
(inspection: coverage-account.py + PR-C analysis):

* 2 groups share (category, type, value, rule) across DISTINCT ASTs:
  B024/B040 (XOR self: 0 — `wffff^wffff` vs `w0100^w0100`; the second
  adds operand-value coverage of a tautology — semantically THIN) and
  CF008/CF009 (switch default = 99 — scrutinee 9 vs 0: different
  switch-density paths, more defensible). Disclosed, not hidden.
* 38 commuted-operand pairs (same cat/type/value/commutative op, e.g.
  A086/A036): operand order is evaluation-relevant and retained, but
  flagged semantically thin — PR-D must NOT add further commuted
  variants.
* 137 (category, value) groups span multiple result types:
  type-differentiated checks — meaningful, NOT duplicates (signedness/
  width differences are preserved by the canonicalisation rules).

### Determinism + stable identities (verified)

2x `--out` byte-identical (corpus150.json, corpus600.json, all 17
generated fixtures); shipped corpus600.json/corpus150.json + generated
fixtures UNCHANGED after regeneration (append-only; regression leg C1).

### Regression (regression-coverage-accounting.sh — 11 legs)

G1 --check no-false-positive; G2 accounting pins; C1 determinism;
N1 cross-category dup rejected [RED at base]; N2 within-category held;
N3 historical exempt; N4 new AST accepted; N5 state variant accepted;
M1 guard-off mutation (detector IS the guard) [RED at base]; M2
AST-only mutation (guard is state-sensitive) [RED at base]; C2
accounting detects an introduced duplicate. RED-at-base evidence:
`build/qual-regression/prc-evidence/`.

Reproduction (PR-C):

```sh
python3 tests/qual/gen_corpus.py --check
python3 tests/qual/coverage-account.py            # dual counts + gap table
python3 tests/qual/coverage-account.py --json     # machine-readable pins
sh tests/qual/regression-coverage-accounting.sh   # 11 legs
```

## M9 corrective PR-D — Stage 3 corpus expansion: 1,800 → 2,491 executed / 2,405 DISTINCT (work/m9/13-stage3-expansion, v1.0.36 -> 1.0.37)

OWNER TARGET (definitive, Part 4): **≥ 2,400 DISTINCT LOGICAL CHECKS**
(unique canonical/AST signatures), each PR-C gap-table category
allocation satisfied, executed records allowed to exceed 2,400
(append-only). PR-D delivers the S1 engineering package: NO compiler
changes, NO evaluator changes (oracle v2.3 post-F06/F08 unchanged).

### What was added

* **+691 stage-'2400' records** (1,800 → 2,491 executed; 2,510 total
  records incl. 19 exclusion-validation), EXACTLY the PR-C
  coverage-gap-table primary-allocation gaps: arith 69, conv 64,
  promo 38, bitwise 53, shifts 42, ptrs 52, arrays 44, structs 55,
  bitfields 48, fptrs 29, varargs 33, recursion 29, control 40,
  volatile 29, init 66. `gen_corpus.py` enforces the allocation
  EXACTLY (stage-2400 count mismatch is a hard error — no slack).
* **Result: 2,405 unique AST signatures** (floor 2,400 MET, +5 head-
  room); canonical (AST+state) 2,417; duplicate surplus 86 = 57 cross
  + 29 within — IDENTICAL to the stage-1800 historical surplus: the
  691 additions contribute ZERO new duplicates. All 15 per-category
  primary-allocation gaps → **0** (coverage-account.py).
* **Method — candidate-picked families** (10 saturated categories):
  a deterministic picker (disposable: build/qual-regression/s3pick/)
  enumerated parameterised families (fresh offset pairs + cast widths,
  computed indices, element/static mixing, struct-field + compound-
  literal + sizeof/offset families, bitfield member/separator ops +
  neighbour-preservation write-read-back, table/designator consistency,
  fresh variadic actuals, fresh loop bounds/switch sets, volatile RMW/
  ordering, BSS startup-ordering, ...) and picked the first N
  NON-COLLIDING candidates under the exact stage-2400 guard semantics
  (per-category AST distinctness + GLOBAL canon_sig, corpus order),
  evaluating every candidate with the independent evaluator at pick
  time (Reject/Ledger/unemittable skipped — fail-closed). Rule text
  embeds the evaluator-computed value (the oracle is authoritative).
* **Genuine-distinctness discipline — CORRECTED by the PR-D rework
  (owner directive + QA finding):** the original PR-D report claimed
  "no commuted-operand variants"; independent QA falsified this (see
  the rework subsection below). What is TRUE now, mechanically:
  the authoring-review detector (`audit_authoring` in gen_corpus.py)
  hard-rejects any stage-2400 addition that commutes an earlier
  same-category record (commutativity-normalised signature) or
  disguises one by renaming a static to a declared twin
  (name-normalised signature); regression legs D1/D2 prove detection
  of injected variants, M3 proves the detector is the mechanism.
  Remaining distinctness routes per owner directive: new boundary
  values, type/signedness combinations, state interactions
  (prelude/stmts/comma ordering), structural forms — NOT commuted,
  NOT renamed, NOT thin.
* **Append-only (verified):** stage-150/600/1200/1800 records preserved
  verbatim per category (historical executed prefix byte-identical);
  corpus150.json/corpus30.json + corpus150.c/corpus30.c byte-identical;
  batch fixtures are a runner property recomputed from the executed
  order — b1 (first 120 executed, all historical) byte-identical,
  b2..b21 re-split (the stage-2 sn-window — ST008/ST009/ST016 writers
  + ST049/ST050 readers — stays ENTIRELY inside batch 12, verified
  programmatically); HIST_EXECUTED_MAX + GLOBAL_DISTINCT_GUARD
  baseline UNTOUCHED.
* **Batches:** 21 × ≤ 120 cases (BATCH_CASES unchanged at 120); every
  batch × 6 config re-measured against the 23,552 B budget by the
  runner (loud overflow refusal, never a claim) — see the matrix run
  record in artifacts/qual-corpus600/.
* **Cross-case state:** a shared-env simulation (batch-local static
  persistence, target semantics) over all 21 batches found ZERO
  state-leak mismatches among the additions (the only two shared-env
  deltas, ST015/IN011, are historical reset-stmt cases whose stmts the
  evaluator does not model — on target the stmts write executes before
  the expression; self-contained by design, disclosed in their rules).

### Dual counts (stage-2400, measured — never conflated)

| Figure | Value | Meaning |
|---|---:|---|
| executed records | 2,491 | plan categories 2,486 + representation 5 |
| unique AST signatures | **2,405** | owner-directive baseline: DISTINCT logical checks — floor 2,400 MET |
| canonical unique (AST+state) | 2,417 | state-sensitive refinement (+15 state-variant groups vs 12 historical) |
| duplicate surplus | 86 | = 57 cross + 29 within — UNCHANGED from stage-1800 (zero new duplicates) |
| remaining to target | -5 (met) | 2,400 - 2,405; primary-allocation gaps sum to 0 |

### Reproduction (PR-D)

```sh
python3 tests/qual/gen_corpus.py --check          # stage-2400 exact counts + guards
python3 tests/qual/gen_corpus.py                  # regenerate corpus + 21 batches
python3 tests/qual/coverage-account.py            # dual counts + gap table (gaps 0)
sh tests/qual/run-corpus600.sh                    # full matrix + NC 7/7
sh tests/qual/run-corpus600.sh --replay-of <run>  # manifest-verified replay (F07)
sh tests/qual/regression-coverage-accounting.sh   # 14 legs (G2 pins = stage-2400; D1/D2/M3 detector legs)
```

### PR-D rework — QA padding finding + authoring detector (2026-12-26)

Independent QA detected that the original Stage 3 package was padded
to hit the 2,400-distinct floor, and the original report's
distinctness claims were false. Owner decision: **strict + automate**.

* **Findings (all independently re-verified, then fixed):**
  * **B1 — 16 commuted-operand pairs** (same category/type/value,
    commutative op, top-level operands swapped): new×new ST148/152,
    ST149/157, ST150/161, ST151/166, ST154/158, ST155/162, ST156/
    167, ST160/163, ST195/199; new×historical B115/156, B086/174,
    AR024/131, AR062/151, AR087/152, ST049/168, ST091/165. The thin
    side of each was removed (for new×historical the NEW record was
    the variant). ST049/ST050 + writers untouched (sn-window intact).
  * **B2 — 2 rename-disguised records:** A193 (`v65535 * w0100`) ≡
    A053 (`wffff * w0100`); B187 (`v65535 ^ wff`) ≡ B131 — removed.
  * **B3 — thin arrays:** 6 varr2 zero-index no-ops (AR127/129/130/
    147/149/150, `varr[k]+0`) + same-index doublings (AR113/AR132);
    AR153 (`varr[2]+varr[2]`, same class QA missed) also removed.
    Mixed-object AR116-120/135-140/155/156 verified genuinely-distinct
    index pairs — kept.
  * **B4 — 6 rule-text arithmetic errors** (value fields correct;
    matrix unaffected): A202 (32768 not 32767), A206 (131076 not
    131071), A220 (65279/255=255), A225 (`w01` is 1, result 2),
    A187 (mod-2^32 wrap stated), B196 (20000&31 = 0). Plus 4 more
    type-vocab mismatches caught in rework (ST163/AR113/AR132/AR151).
* **27 replacements** (structs 11: field comparisons/equality/
  inequality/&&/||/ternary/field+literal/complement/NOT/×literal;
  bitwise 3: nibble swap, ~(s7f&s80), mask-extract>>4; arrays 12:
  computed index, 2 ptrsub, new index pairs/products, strlit−carr;
  arith 1: lu32max%v32b). All state-safe (pure reads / idempotent
  stmts — no cross-batch state leak), all evaluator-verified, rule
  text matches the oracle; 3 historical AST collisions caught and
  re-picked (varr[0]×varr[3], m2[0]+varr[5], carr[0]×varr[2]).
* **Detector:** `audit_authoring` (commutativity-normalised +
  name-normalised signatures, hard error at stage-2400 build) +
  regression legs D1/D2 (injected commuted/rename variants rejected)
  + M3 (detector off → accepted). The detector self-caught one
  replacement during verification (s7f|s80 commutes historical B078)
  — replaced with ~(s7f&s80).
* **Counts unchanged** (27 in / 27 out, all unique): 2,491 executed /
  2,405 unique / 2,417 canonical / 86 = 57+29 / gaps 0 / remaining
  -5. Evidence: matrix 14,946/14,946 + NC 7/7, replay IDENTICAL,
  regression green, sn-window batch 12. Payload figure (corrected per
  QA re-QA observation D2): max **22,910 B / margin 642 B** (QA
  re-QA observed; the implementer's range-based estimate was 22,922 /
  630 — conservative direction, same batch-19 peak).
  The padded original history is preserved (commits 3cd1f33/6317984)
  as honest evidence of what happened; the rework rides on top.
* **Re-QA condition D1 fix (cross-category commutation):** QA found
  A246 (`vneg + v16b`, integer arithmetic) commutes historical IN079
  (`v16b + vneg`, initialisation) — identical state, CROSS-category,
  evading the per-category guard, the global canon guard AND the
  category-scoped detector. FIXED: A246 replaced in place
  (`v16b - vneg` = 10001, arith allocation unchanged — subtraction,
  non-commutative top level); `audit_authoring` extended to
  CROSS-category commutation via a two-pass check (historical owners
  are position-independent — IN079 sits LATER in corpus order than
  the arith additions; logical/comparison ops stay OUT of the
  commutative set so short-circuit state cannot false-positive).
  New regression leg D4 injects the A246/IN079 class (init -> arith):
  RED at 151b668 (category-scoped detector accepted — proven),
  GREEN with the extension. Suite: 15/15. Matrix re-run at the fix:
  14,946/14,946 + NC 7/7 (run 20261225T234800Z-1055998), replay
  IDENTICAL. The 42 historical commuted pairs remain append-only
  EXEMPT (the detector guards NEW stage-2400 additions, not frozen
  history).
* **D3 disclosed residual (value-equivalence, NOT a contract
  violation):** 18 kept arrays records are value-equivalent to other
  records (13 mixed-object varr/m2 pairs + AR131 + 4 carr/varr2
  same-value AR126/128/146/148). They are convention-consistent and
  AST-distinct under the contract's AST+state counting policy — the
  contract counts unique CANONICAL SIGNATURES, not value-distinctness.
  The STRICTEST value-based reading would put the distinct floor at
  2,386 (< 2,400); disclosed as a residual risk for the landing
  record, not acted on (changing it would violate append-only / the
  exact-allocation contract).

## M9.4a — generated cases: generator strand (work/m9/04-generator)

Plan §5 M9.4 items 1-4 (GENERATOR STRAND ONLY — director scope split
2026-12-25: reducer + external-fixture review + machine-route
classification are DEFERRED to M9.4b, a separate package; the M9 gate's
criterion 4 — QA reproduces an intentional failure independently — is
satisfied by M9.4b's reducer demo, recorded there).

| File | Role |
|---|---|
| gen_random.py | VERSIONED (v1) deterministic SEEDED typed-expression-tree generator. Unsigned-first (uint8_t/uint16_t/uint32_t fixed widths; C-correct literal types), bounded depth (--max-depth, default 3) + node budget (--max-nodes, default 12, enforced structurally), explicit inputs (2-3 boundary-biased volatile statics/case, recorded in JSON), result types + exact values from the INDEPENDENT evaluator (M9.2/M9.3 oracle — every intermediate validated: overflow, shift counts, division, sequencing). Randomness HOST-SIDE ONLY (random.Random(seed)); same seed → same bytes VERIFIED by --determinism-gate. Rejection policy: Reject → excluded + reason histogram; Ledger → excluded, recorded (LD1-LD6 boundary), never guessed. Corpus = schema-2 compatible (corpus_version "2", stage "random"); batches ≤ 200 cases (gen_corpus discipline; ~23 KB planning budget — the driver/lld enforce the real fit loudly). --check regenerates and compares CANONICAL IDENTITY (M9-F03: sha256 of the stable serialisation of CANONICAL_IDENTITY_FIELDS — seed/generator_version/params/statics/cases/batches/reject_histogram — plus whole-file fixture hashes; python_version etc. are PROVENANCE: recorded, never identity). |
| random100-seed20261225.json + fixtures/random100-seed20261225.c | COMMITTED frozen pilot corpus (100 executed cases; 13 rejects at generation: 8 shift-count-out-of-range, 5 zero-divisor; 0 ledger; frame 516 B). Expected values live OUTSIDE (evaluator over the JSON). |
| run-random.sh | Pilot + SCALE/nightly runner. Gates (fail-closed): target-assert, evaluator self-test, ledger sanity, generation gate (pilot: regeneration hash check; scale: DETERMINISM GATE FIRST — §5 M9.4 item 3), independent corpus cross-check (every record re-evaluated; frame reconstructed from recorded hex). Batch images built per config; frames concatenated vs the canonical evaluator frame (compare-eval.py; expected-side length vs CANONICAL length — D-MED). Quotas: --wall-time-secs (default 3600) / --disk-quota-mb (default 512) — stop at the fixed quota, publish completed/rejected/unrun (a quota stop is PARTIAL — incomplete by design, never a pass). NC 7/7 + replay via --replay-of. `QUAL-RANDOM VERDICT:` exit 0/1/3. |

Shared-tool extensions (M9.4a, backward-compatible — all six existing
runners re-run green, see regressions below): obs-eval.py `--seed`
(default N/A); replay-check-eval.py STABLE + "seed"; summarize-eval.py
`--extra KEY=VAL` (repeatable) + unrun>0 → PARTIAL.

M9-F09 (v1.0.39): summarize-eval.py requires `--manifest` and validates
completeness fail-closed via the shared evidence-validate.py contract
(structure, identity, semantic consistency, manifest scope, negative-
control completeness) before any verdict — empty/duplicate/missing
 evidence is FAIL, never PASS; quota stops are PARTIAL. summarize.py
uses the same contract (manifest optional until the PR-F pilot manifest).

Measured results (2026-12-25, py65 CPU adapter, level C):

- **Determinism gate**: PASS (seed 20261225, count 100; same seed →
  identical bytes; different seed → different bytes; generator v1,
  python 3.14.10 recorded in the corpus JSON).
- **Pilot 100**: run-random.sh — 200/200 comparisons (2 configs × 100),
  NC 7/7, replay IDENTICAL (200 × 30 stable fields), payload 11,235 B
  (O0-flto) / 11,615 B (Os-noflto) — single image, well under budget.
- **Scale 1,000** (after the gate): run-random.sh --count 1000 —
  2000/2000 comparisons (2 configs × 1000, 5 batches), NC 7/7, replay
  IDENTICAL (2000 × 30), 23 s elapsed end-to-end incl. gates+generation;
  payloads 17,297-22,903 B (max margin ~649 B under the 23,552 B
  planning budget — thin at Os; the driver refuses overflow loudly);
  rejects at generation 95/1095 attempts (57 shift-count-out-of-range,
  37 zero-divisor, 1 signed-overflow; 0 ledger); frame 5,164 B.
- **Batch benchmark → overnight cap**: measured ~87 checks/s
  end-to-end (2000 checks / 23 s incl. gates); ~1.5 s per 200-case
  batch image (build+run); 1.3 MB disk per 2000 checks (~65 MB per
  100k). 100,000 checks ≈ 19 min compute — the default 3600 s wall-time
  quota bounds a run at ~300k checks; a 14400 s (4 h) overnight quota
  bounds ≈ 1.2M. The 100k/night run is an OWNER OPS decision
  (outstanding item, not claimed).
- **Quota capability**: --wall-time-secs 1 → both configs stop at the
  quota; published completed=0 rejected=13 unrun=400; NC SKIPPED
  marker (nothing failed); verdict PARTIAL (exit 3) — never a pass.
- **Regressions (shared-tool edits backward-compatible)**: run-qual.sh
  18/18+NC7 PASS; run-qual-eval.sh 174/174+NC7 PASS; run-corpus.sh
  447/447+NC7 PASS; run-corpus600.sh 4014/4014+NC7 PASS; run-sweeps.sh
  4/4+NC3 PASS; run-optlevels.sh 12/12+NC3 PASS.

Reproduction (M9.4a):

```sh
python3 tests/qual/gen_random.py --seed 20261225 --count 100 --determinism-gate
python3 tests/qual/gen_random.py --seed 20261225 --count 100 --check
sh tests/qual/run-random.sh                        # pilot leg: 0/1/3
sh tests/qual/run-random.sh --replay-of artifacts/qual-random/<run>
sh tests/qual/run-random.sh --count 1000 --seed 20261225   # scale (gate first)
sh tests/qual/run-random.sh --count 200 --seed 777 --wall-time-secs 1  # quota
```

Suite leg: `qual-random` in tests/m3/legs.conf (leg count 39 → 40;
BOUNDED pilot: committed corpus × 2 configs; the scale/nightly runs are
STANDALONE — the M9.3a-i/ii precedent: legs stay bounded).

## M9.4b — reducer + classification + external fixtures (work/m9/04b-reducer)

Plan §5 M9.4 items 5-7 (the deferred strand of M9.4) + M9 gate
criterion 4 (QA reproduces an intentional failure independently).
NO compiler changes; the M9.1-M9.4a evidence + infra are preserved.

| File | Role |
|---|---|
| reducer.py | Fault injection → detection → REDUCTION. Inject: deterministic AST-level operator swap on the FIRST executed case with a swappable top-level bin whose swapped post-conversion value differs (evaluator-verified; oracle corpus JSON NEVER modified — only a disposable fixture copy is edited; frame width + case count preserved → detection lands on EXPECTED-MISMATCH, never a length diagnostic). Reduce: stage A isolates the faulty case (unused statements removed; unreferenced statics pruned); stage B bounded simplification (keep-left/right, literal→boundary, cast-type) with THREE gates per candidate — precondition (evaluator Reject/Ledger ⇒ skip, never guessed), failure-preservation (post-conversion hex == expected ⇒ rejected BEFORE any build), build+run+compare verification — plus a (node_count, \|value\|) minimisation objective + tried-set (no oscillation). Records §5 item 6: seed, generator revision (gen_random.py v1), flags, original+reduced source+sha256, reference derivation (oracle case record), every step's gate outcome. --self-check = NC3/NC4 candidate-gate integrity. |
| run-reducer.sh | Demo runner + leg. Gates (fail-closed): target-assert, evaluator self-test, generation determinism (seed 20261225 count 8), corpus cross-check, reducer self-check. CLASSIFICATION routes: repo driver vs DIRECT pinned-clang (the driver's own echoed build command, -o/-Map rewritten — byte-identical raw images verified) + CPU (py65) vs EMULATOR (beebjit via the run-machine.sh discipline: hard-rule-7 path validation FIRST, mkssd read-back, recorded m0run, ASLR bail-retry). Classes: frontend/optimisation/backend/ABI/library/loader/harness/unresolved — decision chain recorded in classify.json. Demo expectation: HARNESS (both compiler routes agree; CPU==emulator; divergence fully explained by the recorded injection recipe). NC 4/4; replay via --replay-of (8 stable fields); qa-reproduction.txt = gate-criterion-4 material (exact command + expected diagnostics). `REDUCER VERDICT:` exit 0/1/3; machine prereqs missing ⇒ honest PARTIAL, never a pass. |
| external-fixtures-review.md | Plan item 5 review (LICENCE VERIFIED, not assumed): GCC testsuite GPLv3+ (runtime exception does NOT cover tests — COPYING.RUNTIME v3.1 is a §7 permission for designated runtime files only); Csmith BSD 2-clause Utah **2007-2018** (verified COPYING; brief's 2007-2017 stale — discrepancy recorded); LLVM Apache-2.0-with-exception (llvm-mos pin NOASSERTION — researcher note). 16-bit-int target: Csmith host checksum INSUFFICIENT; independent target oracle required. Vendoring = OUTSTANDING OWNER ITEM — nothing vendored/installed. |

Measured results (2026-12-25, py65 CPU adapter level C + beebjit level E):

- Reducer pipeline: 2.4 s (inject → detect → stage A → stage B 2 moves
  in 3 builds → final verify). Fault R0001 (`>>`→`<<`, W=4); detect
  `EVAL-DIAG: EXPECTED-MISMATCH@7: expected 30 observed 36`; reduced to
  `((uint32_t)(0u))` — failure preserved at every kept step.
- Full runner: 15 s incl. emulator boot; classification HARNESS
  (driver raw image == direct-clang raw image, sha256 identical;
  CPU == emulator frame `00000000` ≠ oracle `00000001` — fault alive);
  NC 4/4 DETECTED; replay IDENTICAL (8 stable fields).
- --no-machine degradation: PARTIAL exit 3 (explicit UNAVAILABLE).

Reproduction (M9.4b):

```sh
python3 tests/qual/reducer.py --self-check \
    --corpus <generated-demo-corpus.json>       # NC3/NC4 gate integrity
sh tests/qual/run-reducer.sh                    # full demo: 0/1/3
sh tests/qual/run-reducer.sh --replay-of artifacts/qual-reducer/<run>
sh tests/qual/run-reducer.sh --no-machine       # honest PARTIAL route
```

Suite leg: `qual-reducer` in tests/m3/legs.conf (leg count 40 → 41;
BOUNDED demo leg; domains language,negative; emulator beebjit —
degrades to PARTIAL/UNAVAILABLE when prereqs are missing).

## M9 corrective Fix-A — F01 sweep verification + F05 replay evidence (work/m9/05-qualification-hardening, v1.0.27)

M9 promotion SUSPENDED (owner rejection recorded); RELEASE BLOCKING
corrective package. NO compiler/codegen changes — qualification
infrastructure only.

**F01 (CRITICAL) — exact tuple-by-tuple sweep verification.** The
pairs sweep's shift-1 checksum accumulator left a 224-position dead
window per row (y_i·2^(255−i) ≡ 0 mod 2^32 for i ≤ 223) and the
oracle mirrored the lossy spec. FIX: the accumulator + the mirrored
oracle spec are REMOVED; verification is now EXACT — every op (+, *,
&) runs the full 65,536-pair tuple stream and the oracle compares
tuple-by-tuple against expected values re-derived from C/target
semantics (u8→int promotion; * widened u16×u16 since 255×255=65025
is int16 UB; & exact; + exact in int). EVERY result contributes to
verification by construction; any single-pair change, row swap or
compensating error alters the compared stream. Checksum mode was
REMOVED (not kept as a secondary indicator — no lossy spec remains
anywhere in the pairs path). run-sweeps.sh checks = 8 (2 configs ×
(1 unary FNV + 3 exact tuple streams)); adapter rc/status consumed
fail-closed (§3.1 — F02 discipline pulled in with the redesign;
run-optlevels.sh remains for the F02 corrective package).
MEASURED (py65 CPU adapter, level C, 2026-12-26): full matrix wall
~175 s; 8 checks (2 configs × (1 unary + 3 exact tuple streams));
NC 3/3. Step costs — tuple O0: '+' 59,997,640 / '*' 66,291,144 /
'&' 59,801,032; tuple O2: '+' 3,409,485 / '*' 4,329,554 / '&'
1,969,237; unary O0 2,681,010 / O2 1,830,461 (limits carry ≥30%
headroom; O2 tuple needs no hashing — tiny). Regression costs:
regression-m9f01 (30 cases) ~30 min; regression-m9f05 (32 cases)
< 2 s.

**F05 (MEDIUM) — replay evidence validated before comparison.**
replay-check.py / replay-check-eval.py accepted two EMPTY files
("IDENTICAL — 0 records" rc=0). FIX: shared validator
(replay-validate.py) runs BEFORE any comparison; required-field sets
CODIFIED FROM THE EMITTERS + §3.3 (schema-1: 21 stable fields;
schema-2: 30 = 29 stable + seed; plus identity schema/work/run) —
not from the checkers' previous leniency. Rejects (rc=2,
pre-declared diagnostics, never a traceback): EMPTY-EVIDENCE,
MALFORMED-JSON, RECORD-NOT-OBJECT, UNSUPPORTED-SCHEMA,
MISSING-FIELD:<k>, FIELD-TYPE:<k>, DUPLICATE-RECORD,
IDENTITY-INCONSISTENT:{run,manifest,corpus},
IDENTITY-INCOMPATIBLE:<field> (cross-stream), MANIFEST-* (with
--manifest: the declared-run-manifest completeness check — two
equally-broken sets are rejected, never IDENTICAL). Without
--manifest completeness is UNVERIFIED and the output says so loudly
(REPLAY-WARN). Replay IDENTITY stays distinct from test SUCCESS
(K2: faithful replay of a FAILED run = IDENTICAL rc=0).

**PR-J (v1.0.44) — evidence integrity and provenance (D-1, D-2, D-5,
D-6, D-7).** The external audit reproduced type-valid but
semantically impossible evidence receiving PASS (bogus==bogus hex,
80-char hex for a 4-byte case, case_value 9999 against expected
"00000001", steps -1, frame_len 999/null, absent target-manifest
binding). Original reproductions: /tmp/opencode/m9-prj-repro
(base 4ef56cb); post-fix re-runs: /tmp/opencode/m9-prj-verify.
FIX (all reject rc=1/rc=2 with the pre-declared diagnostic):
- Expected-side encodings ALWAYS validated (oracle-derived):
  HEX-ENCODING (uppercase hex, width = 2×(case-type width in bytes)
  from the evaluator ABI table; schema-1 fixed 4-digit),
  CASE-TYPE-UNKNOWN, ORACLE-EXPECTED (expected_hex re-derived from
  case_value+case_type: value mod 2^(8w), two's complement).
- Counters (STATS-INVALID/STATS-LIMIT): non-negative ints (never
  bool); COMPLETE ⇒ limit present; steps ≤ limit × batch_count.
- Frame metadata (D-2): FRAME-LEN (PASS ⇒ positive int),
  FRAME-LEN-UNIFORM (one frame per run), FRAME-WIDTH (== canonical
  2 + Σ 2×width_bytes over executed corpus cases — uniformly-wrong
  lengths detected where derivable).
- Corpus + oracle binding (D-6): `--corpus PATH` on summarize-eval.py
  and replay-check-eval.py (replay: requires --manifest). The corpus
  is a committed oracle-side input: CORPUS-IO/SHA/MALFORMED/CASE/
  FIELD/TYPE/VALUE/EXPECTED bind every record to the corpus +
  evaluator re-derivation. WITHOUT --corpus the semantic/corpus
  binding is explicitly NOT verified — the summary/replay output says
  so (never a silent pass; limitation leg L1 pins the residual).
- D-1 provenance: schema-3 manifests REQUIRE inputs.
  target_manifest_sha256 (absent/null/malformed = MANIFEST-MALFORMED
  at load; the record-side binding is UNCONDITIONAL —
  MANIFEST-TARGET-MANIFEST); gen-run-manifest.py REQUIRES
  --target-manifest (generation-side enforcement). Legacy v1/v2
  manifests keep their labelled behaviour (LEGACY-V1/LEGACY-V2) and
  never establish v3 guarantees.
- Fixture alignment (documented, intent-preserving): F05/F07/F09/F10
  synthetic expected_hex values now follow the emitter contract
  (obs-eval.py emit_hex: int = 16-bit target type ⇒ "0002" for value
  2); the previous "30303032"/"02" widths contradicted the ABI table.
  Verified against genuine evidence: 30,180/30,180 records PASS the
  new checks with corpus binding VERIFIED (corpus600) and
  200/200 (random100 pilot).
- Permanent regression: regression-m9prj-evidence-integrity.sh
  (24 cases: every D-class mutation + legitimate neighbours +
  E14 harness challenges + generation-side leg).

**Regressions** (both fail on c6a0dcf by design; preserved evidence:
artifacts/qual-m9-phase1/regression-f0{1,5}-run-c6a0dcf.txt +
build/qual-regression/fix-a-evidence/regression-f05-extended-
run-c6a0dcf.txt):

- regression-m9f01-sweep-accumulator.sh — 30 cases: L1 (exact
  y<224 reproduction, full matrix) + L2 (clean, full matrix)
  preserved; N0 clean targeted control; 25 source-level NC legs
  (first/last pair; row first/middle/last position; y positions
  0,1,31,32,127,128,223,224,254,255 — QA closure: dead-window
  boundary 223 AND visible-window 224/254/255; whole row; multiple
  rows; swapped positions; compensating errors; wrong +/*/&
  results; missing; duplicated; wrong iteration count) each at
  O0 AND O2 (targeted, affected op); N27/N28 truncated/malformed
  streams (frame-level, owner-permitted class). Every injected
  defect → explicit FAIL (rc=1 + intended SWEEP-DIAG class);
  legitimate controls → PASS.
- regression-m9f05-replay-evidence.sh — 32 cases (16 × 2
  checkers): E1-E12 rejects (QA-tightened: rc=2 + the INTENDED
  specific diagnostic, not a crash) + K1-K4 preserved (K2 failed-
  run replay IDENTICAL; K3 drift; K4 count-mismatch — behavior
  already correct, kept passing).

## M9 corrective Fix-B — F02 fail-closed execution contract (work/m9/05-qualification-hardening, v1.0.28)

RELEASE BLOCKING corrective package; M9 promotion SUSPENDED. NO
compiler/codegen changes — qualification infrastructure only. Closes
the REMAINING F02 surface (Fix-A/v1.0.27 had made run-sweeps.sh
fail-closed early): run-optlevels.sh consumed neither the adapter rc
nor its status — `__asm__ volatile("brk");` after the final output
char produced `OPTLEVELS VERDICT: PASS` in all 12 configs.

**Owner execution contract (ALL must hold for a pass).** Compiler
succeeded; artifact exists+valid; completion symbol resolved (exactly
one, unambiguous); adapter rc CAPTURED IMMEDIATELY (`rc=$?` before any
other command — NEVER reconstructed from JSON status); evidence
exists+parses; schema+mandatory fields valid; status COMPLETE;
termination point reached; no timeout/crash/illegal-instruction/
unexpected-BRK; complete expected output matches; all required
observations present; no config/batch silently omitted.

| File | Role |
|---|---|
| exec-validate.py | SHARED execution-contract validator (single source). Modes: A `--rc N --adapter-json PATH [--expected-len N] [--wrapped]` (single execution); B `--batches D1,D2 --rcs R1,R2 [--expected-len N] [--wrapped]` (batch-split runners: per-batch evidence contract + concatenated total length — a failed/missing/invalid batch FAILS the run); C `--capture-file PATH --expected-frame-str STR [--count N]` (raw emulator capture: exists+non-empty+frame exactly N times). Pre-declared diagnostics: `EXEC-DIAG: EVIDENCE-MISSING / EVIDENCE-MALFORMED / EVIDENCE-SCHEMA / ADAPTER-RC / STATUS-NOT-COMPLETE / STATUS-UNDECLARED / FRAME-LENGTH / FRAME-UNWRAPPED / BATCH-TOTAL-LENGTH / CAPTURE-MISSING / CAPTURE-FRAME-COUNT`. EVERY declared adapter failure class is consumed (BRK / ILLEGAL opcode / ILLEGAL / UNRECOGNISED call / VECTOR-FETCH / STEP-LIMIT) — rc and status are checked INDEPENDENTLY (nonzero rc with valid JSON fails; rc=0 with failure status fails). Exit 0 valid / 1 invalid / 2 usage. |
| exec-validate-lib.sh | Sourced entry points (`exec_validate_run` / `exec_validate_batches` / `exec_validate_capture`) — shell adaptation only; ALL logic lives in exec-validate.py (runners must not re-implement checks inline). Source after setting `QUAL`. |

**Runners refactored onto the shared contract (all nine + reducer.py):**
run-qual.sh, run-qual-eval.sh, run-corpus.sh (single mode, `--expected-len`
frame length; invalid evidence => FAIL record, never a silent skip);
run-corpus600.sh, run-random.sh (batch mode — the rc DERIVED from JSON
status is REPLACED by the immediately-captured `$?`; per-batch
FRAME-MALFORMED gate moved into the validator; quota-stop configs stay
PARTIAL/unrun-published by design); run-sweeps.sh, run-optlevels.sh
(single mode — the F02 primary fix); run-reducer.sh (direct-clang route
+ reducer.py `Rig.run_cpu` consume the actual adapter rc through
exec-validate.py); run-machine.sh (capture mode — level E evidence
validity: frame present exactly once). The ADAPTER-ENV stub in
run-qual/run-qual-eval/run-corpus is REMOVED: empty/unparsable
adapter evidence is EVIDENCE-MISSING => FAIL (fail-closed, §3.4).

**Regression EXTENDED** (`regression-m9f02-failclosed.sh`, L1–L5
preserved + owner NC matrix L6–L16): L6 BRK-before-output, L7
BRK-midway (run-optlevels FAIL + adapter records BRK); L8 illegal
opcode `.byte $02` AFTER correct output (QA-devised, RUNNER level —
closes the Phase-1 coverage gap: a fix consuming BRK but NOT ILLEGAL
fails this leg); L9 infinite loop AFTER correct output => STEP-LIMIT
(QA-devised, RUNNER level); L10 adapter nonzero rc with apparently
valid JSON => ADAPTER-RC; L11 rc=0 with failure status (correct output
+ incomplete execution) => STATUS-NOT-COMPLETE; L12 missing/truncated/
malformed JSON; L13 missing mandatory fields; L14 completion symbol
ZERO occurrences (llvm-nm wrapper injection, disposable tree) =>
SYMBOL-AMBIGUITY x0; L15 MULTIPLE occurrences (source injection:
`static void __after_main` — llvm-nm shows T + t) => x2; L16 failed
INTERMEDIATE batch (corpus600-b2 BRK; batches 1/3/4 valid) =>
run-corpus600 FAIL. Source-level injection uses disposable tree
copies; evidence-level injection (L10–L13) disposable evidence files.
Fails against c6a0dcf by design (L1/L2 verdict PASS there).

**DYNAMIC family audit** (`audit-family-f02.sh` — Phase-1's was
inspection-level, residual risk #1): EVERY runner is executed with a
BRK-injected DISPOSABLE fixture (run-reducer/run-random via the
disposable gen_random.py emitter patch; run-random in scale mode —
fresh generation, no committed-fixture hash comparison) and MUST FAIL
rc=1 for the intended reason (adapter records BRK / frame absent).
UNAVAILABLE routes (missing beebjit/ROMs) are recorded honestly,
never a pass. Evidence: build/qual-regression/<stamp>-<pid>-fam-audit/.

**Deferred cosmetic closed** (QA Fix-A discrepancy 2): sweep-oracle.py
usage string now says `emit unary | emit tuples OP` (the parsing form —
`emit tuples:OP` was never accepted).

## M9 corrective Fix-C — F03 generator reproducibility + F04 branch governance (work/m9/05-qualification-hardening, v1.0.29)

RELEASE BLOCKING corrective package; M9 promotion SUSPENDED. NO
compiler/codegen changes — qualification infrastructure + governance
config only. Both defects reproduced on c6a0dcf (Phase-1 regressions
exit 1 by design) and root-caused; fixes below.

**F03 (HIGH) — canonical corpus identity separated from environmental
provenance.** gen_random.py embedded `sys.version` in the corpus JSON
and --check compared WHOLE-FILE sha256: regenerating under a different
supported interpreter failed the gate on the python_version line alone
(C fixture byte-identical). FIX: the corpus JSON is split conceptually
into CANONICAL IDENTITY — `CANONICAL_IDENTITY_FIELDS` (corpus_version,
corpus_id, generated_by, generator_version, seed, count_requested,
count_generated, params, target, note, abi_facts, statics, arrays,
funcs, structs, unions, cases [expressions/values/types], ledger_cases,
reject_histogram, ledger_exclusions, batches) — and PROVENANCE
(python_version and any future host metadata; `PROVENANCE_FIELDS`).
--check now compares sha256 of the STABLE serialisation (json
sort_keys + fixed indent, the same parameters write_corpus uses) of the
canonical fields + whole-file sha256 of the fixtures (which embed no
provenance); a missing identity field on the committed corpus is a
loud malformed-corpus FAIL. The committed corpus is NOT regenerated —
it stays byte-identical; the interpreter is printed as run evidence.
SUPPORTED-PYTHON POLICY: CPython 3.12.x / 3.14.x — verified on this
host 3.12.16 + 3.14.10; 3.13.x UNAVAILABLE here (audit host recorded
the same) — honest UNAVAILABLE, never a silent pass. Determinism
basis: only random.Random(seed) MT19937 calls used here
(random/choice/randrange/choices — stream-stable across those
versions); sort_keys JSON; no host/time/locale/hash-seed dependence.
Regression EXTENDED (`regression-m9f03-genrepro.sh`, 14 cases): L1a/L1b
same seed same interpreter (repeat), L2a every AVAILABLE interpreter
(3.12 + 3.14 PASS; 3.13 honest UNAVAILABLE note), L2b1 metadata-only
diff must NOT false-fail, L2b2 extra provenance field must NOT
false-fail, L3a add-key+reformat FAIL, **L3v VALUE-FLIP** (QA gap —
expected hex AND value of a case tampered; stronger than L3a) FAIL,
L3e expression FAIL, L3t type FAIL (never-a-no-op flip), L3p generation
parameter FAIL, L3h reject histogram FAIL, L3g generator version FAIL,
L3b fixture .c FAIL. Fails against c6a0dcf by design (L1b/L2a/L2b*).

**F04 (HIGH) — branch governance enforced via trusted destination
information.** pair_policy() accepted any non-milestone source → main
as "maintenance" (no feature-PR rejection), any source → milestone as
"intermediate" (no work↔milestone matching), any milestone → main as
"promotion" (no expected milestone): the audit's 3 invalid combos
passed. FIX (tools/check-version-bump.py): the checker takes TRUSTED
destination inputs — `--expected-milestone milestone/mN` (the milestone
currently being integrated; pinned in the workflow) and
`--allow-maintenance` (passed only on the explicitly approved
maintenance route): work branches (`work/mN/...`) target their MATCHING
milestone ONLY (intermediate +0.0.1); only the EXPECTED milestone
promotes (milestone/mN→main, +0.1.0 patch-zero); direct feature PRs to
main (any other source, incl. EMPTY source) are REJECTED; maintenance/
hotfix requires BOTH the recognised `work/hotfix-*` routing AND the
explicit approval flag; malformed names (milestone/foo, work without a
milestone segment) and a promotion pair without --expected-milestone
fail loudly; both mirrors at both ends; stale target stays in the
workflow. PR-cannot-redefine-policy: the workflow gains an IMMUTABILITY
step — if the PR touches tools/check-version-bump.py,
.github/workflows/version-bump.yml or tests/ci/test-version-bump.sh it
FAILS loudly (governance config is trusted: it rides the separate
approved landing route with local fixture evidence, §2.2 manual
equivalent); the policy a PR is judged by is therefore never changed
by that PR itself. Fixture suite EXTENDED
(tests/ci/test-version-bump.sh): all valid/invalid milestone combos
(m9–m17 matching intermediates; cross-milestone; malformed
milestone/m01/milestone/m1x), empty/malformed sources, expected-
milestone promotion (right/wrong/missing), unapproved maintenance,
maintenance arithmetic, mirror mismatches, patch skips, missing/
malformed versions, stale bases, concurrent PRs. Regression EXTENDED
(`regression-m9f04-pair-policy.sh`, 17 cases): audit R1/R2/R3 +
QA-devised cross-milestone work/m9→milestone/m10, malformed
milestone/foo dest, empty source→main, unapproved hotfix, malformed
work source, promotion without expected milestone, wrong-milestone
promotion — all REJECT; legitimate matching intermediate (m9/m10),
expected-milestone promotion, recognised+approved maintenance, mirror
agreement — all PRESERVE. Fails against c6a0dcf by design (R1/R3 rc=0
there; R2 rc=2).

## M9 corrective PR-A — F06 conditional-operator type/value separation (work/m9/10-oracle-replay-hardening, v1.0.33)

External audit (ADR 0020 family) reproduced **M9-F06 (HIGH)** at 4c057a1
(pinned compiler O0 AND O2, normal completion — compiler NOT implicated):
the evaluator `cond` node COUPLED type to value. (a) It EXECUTED pure
unselected branches to establish their type — rejecting well-defined
programs (an unselected division/remainder by zero, an unselected
invalid shift count). (b) When the unselected branch was impure it
ASSUMED compatible branch types — returning the selected branch's type
verbatim (no promotion, no usual arithmetic conversion, no destination
conversion). Independent expected results hand-derived from C99 + the
declared target model (NOT from the evaluator):

| Repro | Correct | At 4c057a1 |
|---|---|---|
| E1 `sizeof(c ? x : (y = 1))` (x u8=255, y u8=0, c=1) | **2** bytes — both branches promote to `int` (6.3.1.1; assignment-expr type = promoted LHS, 6.5.16), sizeof(int)=2 | 1 (uint8_t verbatim) |
| E2 `(c ? -1 : (u = 1u)) < 0` (u unsigned int) | **0** — equal rank, unsigned wins: type `unsigned int`, -1 → 65535; 65535 < 0 false | 1 (int -1 verbatim) |
| E3 `c ? 7 : (1 / zero)` (zero=0) | **7** — the unselected branch is NEVER evaluated (6.5.15); no UB reached | Reject (executed it) |

**Fix (evaluator v2.1 → v2.2) — concerns separated:** A. TYPE — new pure
`type_of(ast, env)` (no execution, NO env mutation, fail-closed Reject
for unanalysable constructs — documented extension mechanism: add a
pure handler + self-test; unhandled kinds are rejected, never typed) +
`cond_common_type()` (C99 6.5.15: struct same-layout only; pointer/null
subset — the evaluator's pointer model carries no pointee class,
documented; arithmetic = promotions + usual arithmetic conversions —
the discipline the pinned target implements and standard compilers
accept even with -pedantic-errors). B. VALUE — condition evaluated
EXACTLY ONCE; ONLY the selected branch executed. C. CONV — selected
value converted to the established common type (pointer/None/struct
passthrough; signed out-of-range → ledger, never guessed). D. EFFECTS —
only the selected branch can produce them; an unselected
potentially-undefined operation is NOT UB actually reached and is
never diagnosed. E. REJECT — unsupported combinations (pointer vs
int, struct vs int, runtime-callee callfp, `break`, unknown nodes)
rejected explicitly, never guessed. `_is_pure`/`IMPURE_KINDS` removed
(the type rule no longer evaluates anything). New self-test rule block
(~35 checks incl. the non-mutation proof: env snapshot equality +
`eval_expr` stubbed-to-raise during `type_of`).

**Adjacent-expression inspection:** every other `eval_expr` kind was
inspected for the same type/value coupling — `assign` (returns the
promoted LHS type: C99-correct), `un "-"`/`~` (promote), `un "!"`
(stage-2 fixed), shifts (separate promotion), logical/comparison ops
(int result; None-as-false matches C pointer semantics), `loop`/
`switch`/`vararg`/struct nodes (value-carried types) — **none couples
type to value the way `cond` did; `cond` was the only instance**.

**Regression** (`regression-m9f06-condop.sh` + `…-driver.py`, 38
cases — accounted SEPARATELY): leg F (fixed tree) 38/38 PASS — every
case checks result TYPE and VALUE independently + final evaluator
state/side-effect counts (E1/E2/E3 true AND false, nested conditionals,
equal AND unequal rank signed/unsigned, uint8_t/int8_t promotions,
uint16_t-vs-int, 16- AND 32-bit arithmetic, selected AND unselected
assignment expressions, unselected division AND remainder by zero,
unselected invalid runtime shift count, selected/unselected calls with
observable effects, nested `&&`/`||`, `!` inside cond, cond inside
sizeof (result-type width) and comparisons, compatible pointer +
null-pointer operands, incompatible → explicit Reject, type-analysis
non-mutation, unsupported → explicit rejection, stage-2 `!` corpus
cases CF077-CF080 re-run). Leg O (base 4c057a1 extracted via git):
the **16 `repro` cases MUST mismatch there** (discriminating power —
a regression that passes at the base proves nothing), the 19 `boundary`
cases MUST still PASS (behaviour the fix must not change), the 3
`newcap` cases are honest NOTEs (type_of API absent at base — new
capability, NOT defect reproducers). Leg T (ADR 0020 rule 4 mutation
probe, DISPOSABLE copy): a `type_of` that EVALUATES (assign handler)
is DETECTED by the state/separation cases (F06-15/35/36 FAIL).
Original failure evidence preserved:
`build/qual-regression/f06-evidence/repro-at-4c057a1.txt`.

**Fast-check outcomes (this package):** evaluator `--self-test` PASS
(170 checks); `--ledger` 6/6; run-qual-eval.sh PASS 174/174 + NC 7/7
(corpus30 CPU matrix — frame byte-identical); regression-m9f06 8/8;
stage-2 `!` cases CF077-CF080 = 1/0/0/1 + self-test `!` rules;
regressions f05 32/32, f03 14/14, f04 17/17. The corpus600 CPU matrix
(10,800 checks) was NOT re-run: the frame is provably byte-identical
(self-test cross-checks every one of the 1,819 records' type AND
value; `emit_hex` depends only on result-type width + value; corpus30
matrix re-run green) — full-matrix rerun remains the Phase-5/O-3
promotion prerequisite, recorded as such. f01 (~30 min) likewise not
re-run (sweep path untouched by this change).

Reproduction (PR-A):

```sh
sh tests/qual/regression-m9f06-condop.sh          # legs F/O/T: 0/1/3
python3 tests/qual/evaluator.py --self-test       # 170 checks
python3 tests/qual/evaluator.py --ledger
sh tests/qual/run-qual-eval.sh                    # 174/174 + NC 7/7
```

## M9 corrective follow-up — M9-F08 shift-RHS double-evaluation (work/m9/10a-shift-rhs-f08, v1.0.34)

Independent QA during the PR-A adjacent review reproduced **M9-F08
(LOW/MEDIUM)** at 46b288c (v1.0.33): the evaluator bin branch evaluated a
shift's RIGHT operand TWICE — once for type/value (`rt, rv = eval_expr`)
and again for the shift count (`_, b = eval_expr`). C99 6.5.7 evaluates
the RHS EXACTLY ONCE, so an impure RHS fired its side effects twice and
the second read could see a mutated env (wrong count). PRE-EXISTING —
verified identical at 4c057a1 (pre-F06): NOT an F06 regression. No corpus
frame impact (no corpus case exercises an impure shift RHS).

Independent expected results, hand-derived from C99 + the target model
(evidence: `build/qual-regression/f08-evidence/`):

| Repro | Correct (C99) | At 46b288c / 4c057a1 |
|---|---|---|
| P1 `1 << (comma(assign ia+=1, 2))` (QA probe) | ia==1 (effect ONCE), value 4 | ia=2 (effect TWICE), value 4 |
| P2 `1 << (comma(assign ia+=1, ia))` | ia==1, count read AFTER mutation = 1, value 2 | ia=2, count 2, value 4 (mutated-env read) |
| P3 `2 << bump()` | cnt==1, value 4 | cnt=2, value 8 |

**Fix (evaluator v2.2 → v2.3):** the first evaluation already yields
`rt` (type) / `rv` (value) — `rv` feeds the shift, `rt` still drives
`promote(rt)`; the redundant RHS re-evaluation is REMOVED. Pure-RHS
type/value provably unchanged (`rv == b` for pure RHS).

**Regression** (`regression-m9f08-shift-rhs.sh` + driver, 23 cases —
accounted SEPARATELY): leg F (fixed tree) 23/23 PASS — every case checks
result TYPE and VALUE independently + final state/side-effect counters.
Leg O (base 46b288c extracted via git): the **6 `repro` cases MUST
mismatch there** (discriminating power), the **17 `boundary` cases MUST
still PASS** (pure RHS across the boundary set: constant/variable counts,
uint8_t/int8_t promotion, 16- AND 32-bit, shift-by-0, wider RHS, nested
pure RHS, and the recorded exclusions — Reject/Ledger as recorded). Leg T
(ADR 0020 rule 4 mutation probe, DISPOSABLE copy): the double-evaluation
RE-INJECTED is DETECTED (all 6 repro cases FAIL) and does not change
pure-RHS behaviour (17 boundary cases stay green under the tampered tree).

**QA PR-A planned mutations N3–N6 folded in** (N2 = shipped leg T): leg M
of `regression-m9f06-condop.sh` injects each into a DISPOSABLE evaluator
copy — N3 cond_common_type skips promotion → DETECTED (F06-01/02/17/36
FAIL); N4 selected type returned without to_common → DETECTED (F06-03/12
FAIL); N5 unselected pure branch evaluated → DETECTED (14 state/UB cases
FAIL); N6 Reject swallowed on unsupported kind → DETECTED (F06-37 FAIL).
F06 regression now 12/12 legs. (F06 fix itself UNCHANGED — the leg M
additions strengthen the suite only.)

**Frame-identical proof:** corpus30/150/600 `--frame` outputs BYTE-IDENTICAL
base vs fix (147/595/8075 B); evaluator self-test corpus cross-check
re-evaluates all 1,800 executed records (type AND value) — PASS; the 9
new F08 self-test rule checks (impure `<<`/`>>` effect-once + mutated-env
count + pure boundary) included. Corpus records untouched.

**Fast-check outcomes (this package):** evaluator `--self-test` PASS
(corpus30 179 checks; corpus150 + corpus600 PASS); `--ledger` 6/6;
run-qual-eval.sh PASS 174/174 + NC 7/7; regression-m9f08 7/7;
regression-m9f06 12/12 (legs F/O/T/M); regressions f05 32/32, f03 14/14,
f04 17/17. The corpus600 CPU matrix (10,800 checks) was NOT re-run — the
frame is provably byte-identical (above); full-matrix rerun remains the
Phase-5/O-3 promotion prerequisite, recorded as such.

Reproduction (F08):

```sh
sh tests/qual/regression-m9f08-shift-rhs.sh          # legs F/O/T: 0/1/3
sh tests/qual/regression-m9f06-condop.sh             # legs F/O/T/M: 0/1/3
python3 tests/qual/evaluator.py --self-test          # 179 checks
python3 build/qual-regression/f08-evidence/repro-f08.py tests/qual/evaluator.py
```

## M9 corrective PR-B — M9-F07 replay-manifest completeness (work/m9/11-replay-manifest, v1.0.35)

External audit reproduced **M9-F07 (HIGH)** at 29e0f77 (v1.0.34): the
run-manifest schema was ONLY `{"record_count": N, "cases": [...]}` — no
configuration dimension, no case×config membership, no batch membership,
no config↔flags check, no target/engine identity. **Attack:** replace
every O0-flto record's config id with O3-flto in two identically-broken
streams (10,800 records; the required O0-flto config ENTIRELY MISSING);
supply a manifest declaring the original scope; `replay-check-eval.py
--manifest` → "IDENTICAL — 10800 records × 30 / completeness verified
against manifest" rc=0. Record count + case set were unchanged, so the
old `manifest_errors` passed. Evidence:
`build/qual-regression/f07-evidence/base-repro-29e0f77.txt` (base false
PASS) and `battery-at-base-29e0f77.txt` (regression red at base: 36/45).

### Correction — versioned, plan-derived manifest (manifest_schema 2)

`gen-run-manifest.py` derives the expected execution scope **BEFORE
execution, from the declared plan + immutable inputs ONLY** (corpus JSON
case/batch plan, the runner's config matrix, target/mode/engine/
evidence-level/seed declarations, hashed --linker/--fixture inputs; a
missing declared input is fail-closed rc=2). It NEVER reads
observations.jsonl — its CLI deliberately offers no observation input,
so the expected matrix cannot be constructed from the output it
validates (ADR 0020 rule 1). Membership defaults to the full Cartesian
product; sparse (non-Cartesian) plans are declared with `--only
CONFIG:CSV` — the schema does not assume a full product.

Schema v2 fields (strict — unknown top-level fields REJECTED, §3.2):
`manifest_schema`, `work`, `plan`, `corpus{id,version,sha256}`,
`target`, `mode`, `engine`, `engine_version`, `evidence_level`, `seed`,
`generator{name,version}`, `configs[{id,opt_requested,lto_requested,
opt_effective,lto_effective}]`, `cases`, `membership{config→cases}`,
`batches[{id,cases}]`, `batch_count`, `record_count`,
`inputs{linker_sha256,fixtures{...}}`. Internal consistency is checked
at load (config ids unique; membership union == cases; batch plan
unique/disjoint/complete; `record_count` == membership total — else
MANIFEST-COUNT-CONTRADICTION).

### Validation — the three concepts, reported separately

Identical evidence can still be incomplete/incorrect, so the checkers
report each concept on its own line:

1. **REPLAY-CONCEPT-1-STRUCTURE** — evidence structural validity
   (validate_stream: fields/types/identity/duplicates).
2. **REPLAY-CONCEPT-2-SCOPE** — execution-scope completeness against
   the manifest, on EVERY side (original AND replay each satisfy it):
   every required (case,config) pair exactly once; no undeclared pair;
   no missing/substituted config (MANIFEST-CONFIG-UNKNOWN/MISSING);
   membership per config (MANIFEST-MEMBERSHIP); config ids agree with
   declared requested AND effective settings (MANIFEST-CONFIG-
   SETTINGS); target/mode/engine/evidence-level identity
   (MANIFEST-IDENTITY); seed (MANIFEST-SEED); corpus version
   (MANIFEST-CORPUS) AND corpus CONTENT hash (MANIFEST-CORPUS-SHA —
   QA D1/M12: the corpus is a declared immutable input, bound like the
   fixtures; schema-1 records predate corpus identity and are skipped);
   fixture identities (MANIFEST-FIXTURE); batch
   plan agreement (MANIFEST-BATCH/BATCHES).
3. **REPLAY-CONCEPT-3-IDENTITY** — replay identity: stable fields
   compared KEY-ALIGNED on (case,config) — record identities compared
   consistently; membership is ORDER-INSENSITIVE by documented policy
   (a pure reordering of records is not drift; a reordering WITH a
   field change still drifts).

A faithful replay of a FAILED run stays IDENTICAL rc=0 (replay identity
≠ test success, preserved) and prints REPLAY-NOTE: it establishes
reproducibility of the FAILURE — "it is not a successful qualification
(verdicts are data)". Without --manifest: "SCOPE: UNVERIFIED —
standalone diagnostic comparison; cannot satisfy a complete-replay
release gate" (never silent). Legacy v1 manifests are accepted under
the compat policy but labelled LEGACY-V1 — record-count + case-set
ONLY, execution scope NOT verified; historical evidence is never
rewritten. Post-fix attack check: the base reproduction fixture now
REJECTS rc=2 (MANIFEST-CONFIG-UNKNOWN O3-flto + MANIFEST-CONFIG-
MISSING O0-flto) against a v2 plan manifest
(`attack-closed-v2-manifest.txt`), and against the legacy v1 manifest
the false "completeness verified" claim is gone (LEGACY-V1 label).

### Runner integration (no silent fallback)

run-corpus600.sh, run-qual-eval.sh, run-corpus.sh and run-random.sh
auto-derive + write `$EV_RUN/manifest.json` BEFORE execution and pass
`--manifest` to the replay checker; replay mode is fail-closed without
it (exit 1, "replay REFUSED"). run-qual.sh (schema-1 pilot, 18 records,
no corpus plan file) is DEFERRED — its replay remains explicitly
UNVERIFIED (checker-labelled) and claims no complete-replay
verification; corpus-less manifest support is a recorded follow-up.

### Negative-control battery — regression-m9f07 (46 cases)

N1 exact O0-flto→O3-flto substitution · N2 entire missing config ·
N3 missing single case/config pair · N4 duplicate pair replacing a
missing pair (structural DUPLICATE-RECORD + U1 proves the scope layer
flags the membership independently) · N5 correct total count +
incorrect membership · N6 incorrect optimisation id · N7 correct id +
incorrect effective flags · N8 incorrect LTO mode · N9 wrong target ·
N10 wrong engine · N11 missing batch · N12 duplicated batch (plan) ·
N13 incorrect corpus version · N14 missing case id · N15 extra
undeclared case · N16 identical incomplete streams · N17 identical
malformed streams · N18 empty observations · N19 empty manifest ·
N20 contradictory manifest counts · N21 unsupported schema version ·
N22 missing required manifest field · N23 invalid field type ·
N24 unknown field · N25 cross-seed replay · N26 truncated final
observation · N27 wrong fixture identity · M12 corpus_sha256 zeroed
(QA D1 — a declared immutable input not validated was the same F07
attack class on the corpus dimension; FALSE-PASSed at 3fa7399) — each
REJECTS rc=2 for its intended diagnostic (schema-1 legs for N1-N3).
Positives: P1 valid
complete matrix (sparse membership), P2 config reordering (documented
order-insensitive policy → IDENTICAL), P3 faithful FAILED-run replay
(rc=0 + not-a-qualification note), P4 manifest config reordering,
P5 legacy v1 accepted + LEGACY-V1 label, P6 legacy missing-cases still
MANIFEST-CASES (f05 compat). U1 scope-layer independence · U2
generator oracle (hand-derived expectation + independent re-hash of
declared inputs) · U2b missing declared input refused · U2c
inconsistent batch plan refused (U2b/U2c pin the generator's rc=2
contract — QA D2: plan/input inconsistency and usage errors exit 2).
At base 29e0f77: 9/45 (36 red — the defect; M12 red too — v2 unknown
there); at 3fa7399 (pre-QA-fix): M12 false-PASS + U2b/U2c rc=1 red
(`battery-d1-red-3fa7399.txt`); post-QA-fix: 46/46.

Reproduction (PR-B):

```sh
sh tests/qual/regression-m9f07-replay-manifest.sh   # 46 cases
sh tests/qual/regression-m9f05-replay-evidence.sh   # 32 preserved
python3 tests/qual/gen-run-manifest.py --corpus tests/qual/corpus600.json \
    --work M9.3 --plan run-corpus600 --config O0-flto:-O0:-flto ... \
    --target model-b --mode 7 --engine py65 --engine-version 1.2.0 \
    --evidence-level C --linker targets/platform/bbc/link.ld \
    --fixture tests/qual/fixtures/corpus600-b1.c ...   # plan-derived v2
sh tests/qual/run-corpus600.sh --replay-of artifacts/qual-corpus600/<run>
```

## py65 route (optional, explicitly prepared — never silently required)

- Pin: **py65 1.2.0** (tested release). Licence: **BSD 3-Clause**
  (Mike Naberezny and contributors) — text verified locally at
  `build/qual-venv/lib/python3.14/site-packages/py65-1.2.0.dist-info/LICENSE.txt`.
- Preparation (offline route, no network at test time):
  `python3 -m venv build/qual-venv && build/qual-venv/bin/pip install py65==1.2.0`
  (with a local wheel cache: add `--no-index --find-links <cache>`).
  The venv lives under `build/` (gitignored) and is NOT required by any
  other suite leg. The M3 suite symlinks it into each fresh snapshot WHEN
  the live tree has it; missing venv/py65 ⇒ run-qual.sh exits 3 (PARTIAL,
  explicit UNAVAILABLE) — never a pass.

## Reproduction

```sh
sh tests/qual/run-qual.sh                     # CPU matrix: 0 PASS / 1 FAIL / 3 PARTIAL
sh tests/qual/run-qual.sh --replay-of artifacts/qual/<run>   # clean replay (fresh dir)
sh tests/qual/run-machine.sh                  # machine route (beebjit; separate verdict)
sh tests/qual/check-goldens.sh                # §14.3 golden rebuild + length check
```

Suite leg: `qual-pilot` in tests/m3/legs.conf (env QUAL_EV/QUAL_BUILD).
`PYTHONDONTWRITEBYTECODE=1` is set by the runners. Manual version-bump checks pass BOTH base mirrors from the destination tip; the plan's single-flag Appendix C form is arithmetic-only at this revision.

## Configurations (6 — explicit LTO flags, never a silent override)

Model B MODE 7, whole-program compilation, `-O0/-O2/-Os` × explicit
`-flto/-fno-lto`. Requested AND effective flags are recorded per config
(parsed from the driver's echoed clang command line). Payload cross-check
vs Appendix A (live tree, 2026-12-24 — EXACT, no divergence):

| Opt | -flto | -fno-lto | Observed stream |
|---|---:|---:|---|
| -O0 | 559 B | 569 B | exact on both |
| -O2 | 448 B | 448 B | exact on both |
| -Os | 535 B | 535 B | exact on both |

## Pre-declared negative diagnostics (§3.1)

| Diagnostic | Meaning |
|---|---|
| `QUAL-DIAG: MATCH` | frame byte-exact vs oracle |
| `QUAL-DIAG: OBSERVED-LENGTH:<n> expected 14` | truncation/duplication/malformed hex |
| `QUAL-DIAG: EXPECTED-SIDE-LENGTH:<n> expected 14` | expected frame length not exactly 14 |
| `QUAL-DIAG: EXPECTED-MISMATCH@<off>: expected <ee> observed <oo>` | content divergence at equal lengths |
| `BRK executed at &<pc>` / `UNRECOGNISED call at &<pc>` / `ILLEGAL opcode &<op> at &<pc>` / `VECTOR-FETCH at &<pc>` | adapter failure classes (rc 2) |
| `STEP-LIMIT exhausted (<n>) — completion missing` | timeout class (rc 2) |
| `BUILD-FAIL(rc=…)` / `SYMBOL-AMBIGUITY(…)` | runner failure classes |

Negative controls (every run; each corrupts a DISPOSABLE copy only —
golden data is never modified): NC1 corrupt expected nibble →
`EXPECTED-MISMATCH@1`; NC2 truncate observed → `OBSERVED-LENGTH:13`;
NC3 duplicate frame → `OBSERVED-LENGTH:28`; NC4 deliberate timeout
(--limit 50) → `STEP-LIMIT exhausted (50)`; NC5 expected trailing
newline → `EXPECTED-SIDE-LENGTH:15`; NC6 expected short (drop `!`) →
`EXPECTED-SIDE-LENGTH:13`; NC7 expected extra byte →
`EXPECTED-SIDE-LENGTH:15`. Any NOT-DETECTED control fails the runner
(harness integrity).

## Evidence layout (§3.2/§3.3)

- Build products: `build/qual/<run-id>/widths/<config>/` (fresh per
  config — memory-report filename collisions prevented).
- Retained: `artifacts/qual/<run-id>/` (observations.jsonl — one JSON
  record per case × configuration with §3.3 fields incl. revision/dirty,
  hashes, argv, cwd, toolchain/SDK, manifest + linker hashes, target/
  mode/opt/LTO requested+effective, memory/stack, engine/version,
  completion condition, limit, seed N/A, oracle version, expected/actual
  bytes, rc, verdict — plus summary.txt, negative-controls.txt,
  replay-command.txt).
- Machine: `artifacts/qual-machine/<run-id>/` (own verdict line).
- Goldens: `build/qual-goldens/<run-id>/` (isolated per build).
- Unique run IDs; destructive reuse of an existing run dir is REFUSED
  (exit 2). Failed runs are preserved (never auto-cleaned).

## Verdicts (§3.4)

`run-qual.sh`: 0 PASS / 1 FAIL / 3 PARTIAL; precedence FAIL > PARTIAL >
PASS. Unique counts are reported separately (programs=1, expressions=3,
configs=6, comparisons=18, checks=18, negative-controls=7). `run-machine.sh`
verifies the frame once + normal return (BASIC prompt after frame) on
beebjit with hard-rule-7 path validation before launch; unavailable
machine = explicit outstanding item, never a pass. CPU results never
prove MOS behaviour; machine results never substitute for the CPU matrix.