# bench/ — BeebCC performance measurement foundation (M6-1)

Contract: PLAN.md §10 (performance policy), docs/m6-plan.md D1–D5,
docs/m6-acceptance-map.md row 1. Evidence discipline §9 throughout:
timeout/crash/missing output = FAILED; skipped ≠ pass; unavailable ≠ pass.

## 1. What this tree is

A measurement foundation, not a workload suite (workloads are M6-2/M6-3).
M6-1 ships ONE trivial probe (`workloads/probe/`) that validates the whole
chain end-to-end: build → disc package → emulate → bracketed cycle window →
checksum verdict → noise floor → report.

Runner: `sh bench/run-bench.sh [workload ...]` (POSIX sh).
Exit codes: **0 = pass, 1 = fail, 3 = partial** (PARTIAL/UNAVAILABLE rows
present, nothing failed). Evidence lands in
`/tmp/opencode/beebcc-check/m6-bench-ev/<run-id>/` (never in git).

## 2. Measurement protocol (D3 — every workload must fill these fields)

Each workload directory carries a `meta` file (shell-sourced key=value):

| Field | Meaning | Probe value |
|---|---|---|
| `WB_NAME` | DFS file name (≤7 uppercase) | `PROBE` |
| `WB_TARGET` | beebcc target | `model-b` |
| `WB_MODE` | display mode (like-for-like across variants) | `7` |
| `WB_OPT` | optimisation flag (recorded; `-O0` baseline for M6-1, `-O2` for M6-2 arithmetic group) | `-O0` |
| `WB_SRC` | C source (relative to workload dir) | `probe.c` |
| `WB_ITER` | workload iteration count (input parameter) | `100` |
| `WB_DEFS` | extra `-D` compiler params (space-separated, unquoted expansion by the runner; M6-2) | — |
| `WB_CKS_EXPECT` | expected output checksum (correctness verdict) | `0x1356` |
| `WB_CK_PREFIX` | checksum token prefix emitted by the program (M6-2; default `PROBE-CK`) | `PROBE-CK` |
| `WB_CYCLES_EST` | ESTIMATED instruction-cycle cost of the measured window (from the linked disassembly: instruction count × cycle weights). D3: estimated costs are REPORTED SEPARATELY from measured cycles — never mixed. | see meta |
| `WB_MARK_BEGIN` / `WB_MARK_DONE` | timing-boundary markers emitted by the program | `PROBE-BEGIN` / `PROBE-DONE` |

Required per-workload declarations (§10 / D3):

1. **Inputs** — exact parameters (iteration counts, buffer sizes, seeds).
   Deterministic fixtures only; no paced/host-dependent input.
2. **Output checksums** — every workload emits a checksum token on stdout;
   the runner compares against `WB_CKS_EXPECT`. Wrong result ⇒ REJECT (§10).
3. **Address alignment** — recorded per workload (buffer alignment, load
   address from the target manifest). Alignment sensitivity is a M6-2
   measurement axis (data-movement group); the probe declares its own
   alignment in `notes.md`.
4. **Timing boundaries** — computation is measured SEPARATELY from startup
   and I/O. The program emits `WB_MARK_BEGIN` immediately before the measured
   region and `WB_MARK_DONE` after it; the runner cycle-measures each marker
   independently (§4). Startup (MOS boot + *RUN + disc I/O) and output I/O
   are excluded from the window by construction: the window is
   `C(DONE) − C(BEGIN)`.
5. **Interrupt policy** — recorded; default = as MOS leaves them (VIAs
   enabled by MOS, no bench-generated interrupts, no CLI-driven IRQs). The
   probe emits no CLI commands that change interrupt state. Any deviation
   must be recorded in the workload's `notes.md`.
6. **Emulator settings** — fixed and recorded for like-for-like comparability
   (§3 below). Any setting change invalidates cross-comparison.
7. **Line endings (owner directive 2026-12-18)** — NEW workloads emit
   CR+LF (`\r\n`, VDU 13 + 10) at end of every emitted line. The BBC
   VDU treats 13 = cursor-to-column-0 (CR alone overwrites the current
   line in place — the div-hw token-swap behaviour the owner observed)
   and 10 = cursor-down-one-line (same column); a true new line needs
   BOTH. On the RS423 tap both appear as raw characters, so token greps
   stay safe. EXISTING workloads keep their recorded `\r` emission
   (evidence + baselines preserved — changing emission changes the
   binary; no rebuild without a re-run decision).

## 3. Adapters (emulator settings)

### 3.1 beebjit — PRIMARY (D1)

Pinned **v0.9.8 @ 0921edac** at `build/upstream/beebjit` — do not bump or
rebuild. ROMs are cwd-relative (`roms/mos3.20/mos.rom` etc.) ⇒ runs execute
with cwd = the beebjit dir.

Invocation (M2-runner pattern, `tests/m2/run-m2-stack.sh:42-52`):

```
setarch $(uname -m) -R ./beebjit \
    -fast -accurate -opt bbc:cycles-per-run=4000 -no-log-stdout \
    -headless -terminal -autoboot -disc0 <disc.ssd> -cycles <budget>
```

- `-no-log-stdout` is REQUIRED for measurement runs: beebjit log lines
  interleave into stdout and SPLIT guest tokens (M6-1 smoke: an
  `unimplemented` log line split `PROBE-CK` mid-token). Guest stdout must be
  a clean marker/checksum stream; use `-log-file` if logs are needed.

- `setarch -R` (ASLR bypass) is the benchmark-harness standard. The runner
  checks `setarch` exists first; if missing it records the fallback honestly
  (plain invocation, logged) — never a silent substitution.
- **A beebjit bail under `-R` is a NEW DISCREPANCY**: recorded, not masked;
  retry stays fallback.
- The fast trio is required: bare `-fast` drops accurate mode (wall-clocked
  VIAs — guest output diverges, smoke-measured in M2); bare `-fast` without
  `cycles-per-run=4000` uses 1M/pass and starves RS423 ticks (banner lost,
  M2 smoke). `-accurate` keeps peripherals cycle-driven.
- Headless I/O: `-headless -terminal` + piped boot commands. RS423 needs the
  `*FX2,1` + `*FX3,5` bootstrap (MOS 3.20 is NOT auto-patched — the
  `-terminal` hack only patches "OS 1.2" ROMs, `main.c:400-425`); the runner
  puts both in the disc `!BOOT` (M5-5 pattern: beebjit DOES execute DFS !Boot).
- `-cycles <N>` budget: deterministic guest-cycle stop (M0/M2/M5 surface).

### 3.2 beebjit `-test-map` completion gate (M0/M6 surface)

With `-test-map`, the &FEE0 page is instrumented (`bbc.c:574-595, 1078-1110`):

- write &FEE1 → reset the 6502 cycle counter;
- read &FEE1 → LOW BYTE of the cycle counter only (windows > 255 cycles
  cannot be read out directly — a surface limitation, recorded here for M6-2/3);
- write &FEE2 with 0xA5 → exit with value 0x434241;
- `-expect 434241` ⇒ beebjit bails unless the run reached that exit point.

The probe writes 0xA5 to &FEE2 as its LAST action; the runner does ONE gated
validation run per round (`-test-map -expect 434241`). Gate failure ⇒ the run
did not reach the intended end point ⇒ FAIL (or PARTIAL if the mechanism
itself is unusable — recorded, never masked). NOTE: this surface was never
exercised in-repo before M6-1 (test.rom not shipped; M0 noted it).

**M6-1 MEASURED RESULT — gate CRASHES (NEW DISCREPANCY, D1 convention):**
the &FEE2 exit path under `-test-map` SEGFAULTS (rc=139, core dumped) in
jit AND interp modes, WITH and WITHOUT `setarch -R` (smoke runs A/B/C/D,
evidence: m6-bench-ev/smoke/). `-test-map` alone (tiny budget, write never
reached) exits 0 — the crash is specifically the exit path (write-callback →
apply_flags/set_exit_value). Crashed runs also LOSE buffered stdout, so a
crashing gate run shows no markers even though the program reached the end.
Verdict: completion gate UNAVAILABLE on beebjit 0.9.8 as pinned; marker-based
validation carries the load. Do NOT bump beebjit (pinned) — record upstream.

### 3.3 B-Em — SECONDARY (optional for M6-1)

Tree: `/home/scottmoore/Workspace/github/stardot/b-em` (isolated HOME via
`BEEBCC_BEM_HOME`, default `/tmp/opencode/bem-home`; launcher conventions
from `tests/launcher/run-launcher.sh:698-717`: `-m3 -autoboot -disc ...
-debug -sp9`, fresh CMOS). Binary + isolated home + DFS ROM must exist or
the adapter records UNAVAILABLE (not a pass).

**M6-2 stdin fix (MEASURED, root cause M6-1b)**: the old line inlined the
multi-line command file into a single `exec <content>` arg → b-em
`push_exec()` tried to open `*FX2,1` as a FILE → "unable to open exec file"
→ stdin EOF → 'continue' with nothing booted → hang rc=124. Fix: pass the
FILENAME to the debugger (`-exec <file>` CLI option, `src/main.c:299/318`
→ `debug_start` → `push_exec`; same convention as run-launcher.sh:717), and
the file holds DEBUGGER commands (`src/debugger.c` helptext), not guest
commands — the guest bootstrap lives in the disc `!BOOT` (same disc as the
beebjit path). Stop point: `breakw FEE2` (the program's final &FEE2 write,
AFTER the checksum emit) then `q` → clean rc=0. VERIFIED on the probe:
breakpoint fired at the `STX FEE2` (value A5); run exited rc=0.

**Headless serial capture: UNAVAILABLE (MEASURED)** — b-em's ACIA TX hook
writes to `sysacia_fp`, which is opened ONLY by the GUI file dialog
(`src/sysacia.c:21-24,49`; `src/main.c` helptext has no serial-recording
option). Guest tokens therefore can never appear in headless stdout. The
runner records B-Em as: rc≠0 = did not complete (PARTIAL); rc=0 + &FEE2
breakpoint evidence = EXECUTED to end point, checksum verdict carried by
beebjit (PARTIAL row — never a silent pass, never a workload FAIL).

**Cycle reporting**: no established headless cycle-stat surface is confirmed
in-repo (docs/hardware/bem-headless.md covers breakpoint cycles only) —
UNAVAILABLE unless output provably contains cycle stats. Never a silent
pass; NO B-Em cycle numbers are reported for M6-2.

## 4. Cycle measurement method (measured machine cycles)

beebjit guest-cycle accounting is deterministic for fixed disc + fixed input
(M2 record: "runs replay given the same disc+image"). Measured cycles are
obtained by **budget bisection on `-cycles`**:

- `C(marker)` = the minimum cycle budget at which `marker` appears in captured
  stdout (a run that hits the budget before emitting the marker does not
  contain it). Bisection converges to the exact emission cycle ±1.
- Measured computation window = `C(PROBE-DONE) − C(PROBE-BEGIN)` — excludes
  MOS boot, disc I/O and program startup by construction (D3 timing
  boundaries).
- Estimated instruction cost (`WB_CYCLES_EST`, from disassembly) is reported
  alongside but kept separate; variance sources (§10): branch direction, page
  crossing, I/O wait states, interrupts.

## 5. Noise floor (D5)

The 5% regression threshold is calibrated BEFORE application: the runner
repeats the full measurement round `BEEBCC_BENCH_REPEATS` times (default 5;
D5 asks 5–10) and reports min/max/spread per metric. If cycle counts are
deterministic (expected on beebjit), spread = 0 and the 5% gate applies to
deterministic deltas; host wall-clock noise is reported but does NOT enter
the cycle gate. Any nonzero spread is reported as-is and the threshold is
revisited (§10: "Revisit the threshold after measuring noise").

## 6. Regression policy application (§10 / D5)

- REJECT: incorrect results (checksum mismatch), memory overflow (footprint
  vs manifest capacity), broken ABI contracts.
- FLAG for review: loss of fit, or a REPRODUCIBLE increase > 5% in cycles or
  loaded bytes — absolute AND relative changes shown, with the measured noise
  floor alongside. Documented size-vs-speed trade-offs allowed when the target
  still fits.

## 7. Report format (per run; columns per acceptance row 1)

```
workload | metric | baseline | current | abs delta | rel delta | noise floor | stack peak | loaded bytes | verdict
```

Plus, per run: exact commands, RCs, disc sha256, ROM hashes, toolchain
version, git HEAD, setarch mode, emulator settings, interrupt policy,
timing-boundary markers, estimated vs measured cycles, and every
PARTIAL/UNAVAILABLE row with reason.

## 8. Layout

```
bench/
  README.md            <- this protocol
  run-bench.sh         <- runner (POSIX sh; RC 0/1/3)
  workloads/
    probe/             <- M6-1 chain-validation probe (M6-2/3 add workloads here)
      probe.c
      meta             <- workload declaration fields (§2)
      notes.md         <- alignment / interrupt policy / estimates detail
```

## 9. M6-1 verdicts and known gaps

See `/tmp/opencode/beebcc-check/m6-1-report.txt` for the M6-1 run record:
per-deliverable verdicts, exact commands + RCs, measured vs expected probe
cycles, noise-floor spread, and what M6-2/M6-3 must know.
## Optimisation-matrix knob (M6-4b, docs/m6-plan.md D8)

`bench/run-bench.sh` accepts `BEEBCC_BENCH_BUILD_FLAGS` — it REPLACES the
meta `WB_OPT` token for the driver invocation (multi-token allowed, e.g.
`-Oz` or `-O2 -fno-lto`). Default (unset) = the meta value; the meta
defaults are unchanged. `bench/matrix.sh` drives the flag x workload loop
(REPEATS=1 — noise floor 0 measured at M6-1b; B-Em skipped by knob —
UNAVAILABLE recorded, not a pass; per-workload CYCLES_HI, with
`BEEBCC_MATRIX_HI_OVERRIDE` for slow -O0 re-runs) and emits a TSV of
window cycles, checksum verdict, loaded bytes and runner rc per cell.
