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