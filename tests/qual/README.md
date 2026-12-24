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