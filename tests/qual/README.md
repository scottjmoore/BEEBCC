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
| replay-check.py | clean-replay stable-field differ |
| summarize.py | summary + aggregate verdict (§3.4) |
| run-qual.sh | ONE-COMMAND CPU regression (6 configurations, 18 comparisons, 7 negative controls) |
| run-machine.sh | MACHINE route (level E) — SEPARATE evidence root + verdict, never conflated with CPU results |
| check-goldens.sh | §14.3 golden rebuild ×4 in isolated fresh dirs + AUTOMATIC 64-hex digest-length check (erratum guard) |
| coverage-index.md | M9.0 baseline + reuse inventory (result classes, existing runners/test IDs, stale entries, reproductions) |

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
| replay-check-eval.py | schema-2 clean-replay stable-field differ (schema 1 rejected — the M9.1 checker's field list does not apply) |
| summarize-eval.py | summary + `QUAL-EVAL VERDICT:` line (§3.4; schema 2 only) |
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
| evaluator.py (v2) | New rules, each with a self-test check: conditional operator (pure-branch type rule + short-circuit), counted loops, switch fall-through/break/default, params + recursion (defined depth), varargs (C99 6.5.2.2 default promotions; repeated va_start re-reads), structs by value (param/return/compound literal), unions (same-member round-trips), funcptr tables, BSS/pointer-BSS statics, enum constants as int. corpus30 frame byte-identical after the extension; `--corpus PATH` on all modes. |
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