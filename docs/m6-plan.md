# M6 plan — Performance (PLAN §8 M6 row + §10 policy)

Contract: "Repeatable comparisons and selected optimisations" — exit
evidence: "Byte, cycle and stack reports for each benchmark.
Correctness suite passes after every change." §10 governs measurement
and the regression policy. Owner directive 2026-12-17: complete M6 with
all available resources; no mistakes (evidence discipline §9 throughout).

## Decisions

D1 Measurement platform: beebjit PRIMARY — established cycle surface
(`-fast -accurate -opt bbc:cycles-per-run=4000` trio + `-cycles` budget
+ `-test-map -expect`, M2-runner pattern) under
`setarch $(uname -m) -R` (director M6 decision, M2 record: ASLR-bypass
beebjit is the benchmark-harness standard; retry stays fallback; a bail
under -R would falsify the mechanism model → report as a new
discrepancy). B-Em SECONDARY (cycle-accurate debug stats where
available). Owner hardware timing = §10 representative spot-check
(owner real Master 128 + LDR proven under D10) — owner-assisted
package; record honestly if unavailable.

D2 Workload selection (§10 table):
- Arithmetic: sieve, CRC16, multiply, divide, fixed-point Mandelbrot →
  cycles per result, code + helper bytes.
- Data movement: copy, fill, pointer traversal, sort → cycles per byte,
  alignment sensitivity, stack peak.
- Graphics: MODE 2 sprite (control: examples/sprite-demo.c), MODE 4
  tile, line drawing, MODE 7 scroll (control: examples/fileutil.c) →
  cycles per frame, screen checksum, footprint.
- Platform: MOS character output, DFS block read, sideways copies (M5
  lib) → end-to-end elapsed cycles, payload throughput, setup overhead.
  Tube transfers DEFERRED (§8: "Repeat M6 measurements for the Tube
  target once M7 works") — recorded, not a gap.

D3 Measurement protocol per workload: inputs + output checksum, address
alignment, timing boundaries (computation measured SEPARATELY from
startup and I/O — marker-bracketed cycle window), interrupt policy
(recorded; default = as MOS leaves them, no bench-generated
interrupts), emulator settings (fixed + recorded for like-for-like
comparability). Same algorithm, display mode and integer widths across
compared variants. Report unavailable competitors honestly (§10).
Distinguish estimated instruction costs from measured machine cycles.

D4 Optimisation matrix: existing -O0/-O2/-Os first; evaluate -Oz/-O3
and LTO variants only after verifying the pinned toolchain AND running
the correctness suite (§10). Preserve an unmodified LLVM-MOS baseline
(same toolchain, no BBC platform flags) to isolate BBC-specific effects.
The driver default choice is M6's reserved measurement decision
(beebcc.py:18-20) — any default change = documented driver change with
test updates, only if measurements support it.

D5 Regression gate (§10 initial policy): reject incorrect results,
memory overflow, broken ABI contracts. Flag any reproducible increase
above 5% in cycles or loaded bytes for review. Show absolute AND
relative changes. Documented size-vs-speed trade-off allowed when the
target still fits. Measure the NOISE FLOOR first (repeated runs, report
spread) before applying the threshold — revisit after measuring noise.

D6 Correctness cadence (§9 + §8 M6 row): the correctness suite passes
after EVERY change — bench-only changes: fast unit checks + Model B
smoke + relevant target legs; product-config changes: full relevant
suite. Suite selection: --milestone m5-5 / --legs (vocab + integrity
fixed at 26d9634).

D7 W3/X2 DFS SRAM directory state-machine modelling (row-5 follow-up:
dfs.rom ~$3108-$3168, latch $FE30/$F4) = stretch research package
(Strata, serial) — informs sideways-copy benchmark interpretation; it
is a correctness quirk, not a performance fix; M6 close does NOT
depend on it.

D8 Optimisation matrix spec (M6-4, director-drafted 2026-12-17):
- Variants: baseline trio -O0/-O2/-Os (existing settings, §10) on ALL
  12 workloads (probe + arithmetic 5 + data 4); extended -Oz/-O3 and
  LTO on/off ONLY after (a) pinned-toolchain verification (record
  clang version + sha) and (b) a correctness-suite run (--milestone
  m5-5 or relevant subset; recorded green) per §10/D4. LTO = platform
  config default (-flto); LTO-off = -fno-lto passthrough (driver
  beebcc.py:50).
- Default choice (beebcc.py:18-20 reserved): pick from measurements
  (fit + cycles); any driver default change = documented change +
  test updates, only if measurements support it; otherwise record
  "no default change warranted" honestly.
- Unmodified LLVM-MOS baseline isolation: raw clang (pinned
  build/toolchain/llvm-mos) -O2 minimal-startup build of ONE
  compute-only workload vs beebcc -O2 same workload — cycles delta =
  BBC platform-config effect (§10 "isolate the effect of BBC-specific
  changes"). Record the delta, no claims beyond it.
- Regression gate (D5/§10): noise floor 0 (M6-1b) → 5% threshold as
  configured; per-workload absolute + relative deltas vs the -O2
  baseline run; rejects (incorrect/overflow/ABI) and >5% flags
  recorded; documented size-vs-speed trade-offs allowed when FITS.
- Linked-assembly review: the M6-2 (mandel 5176.5 cyc/iter) and
  M6-3a (corrected cyc/unit vs hand 6502) observations — review the
  -O2 lowering (16-bit index arithmetic) in linked asm BEFORE
  proposing backend passes (§10 "review final linked assembly").
  Observation-level only; no backend changes in M6 without a
  recorded case.

D9 Hardware-timing protocol (row 8, §10 "hardware timing to check
representative emulator results"; owner-assisted, does NOT gate close):
- Representative pick (M6-4 decides; candidates: div — exact
  1000.0 cyc/div — or mul, plus one data-movement workload).
- Scaled variant: WB_ITER scaled so the bracketed window ≈ 1-10 s at
  nominal 1 MHz (1-10M cycles); bench/ variant built by the
  performance agent (bench tree) at M6-4.
- Owner procedure: load via LDR on the real Master 128, run, time the
  bracketed section with a stopwatch (markers on screen), report
  wall seconds. Check: window_cycles / wall_seconds ≈ 0.9-1.1 MHz
  sanity band (Model B nominal); record measured rate. Master 128
  clock rate recorded as observed, not assumed.
- Owner declines/unavailable → row 8 recorded UNAVAILABLE honestly
  (§9: unavailable ≠ pass); close proceeds on emulator evidence.

## Packages

- M6-1 (performance/Strata): bench/ foundation — tree, protocol runner,
  cycle adapters (beebjit setarch -R + trio + -test-map; B-Em
  secondary), noise floor, report format. Files-first.
- M6-2 (performance/Strata): arithmetic + data-movement workloads.
- M6-3 (performance/Strata): graphics + platform workloads.
- M6-4 (performance/Strata + director): optimisation matrix, default
  selection, 5% gate report, unmodified-baseline isolation.
- M6-5 (qa/Basalt + director): acceptance audit + close record.
- Stretch (researcher/Strata, serial after M6-4): dfs.rom state-machine
  modelling.

## Acceptance

docs/m6-acceptance-map.md (10 rows). Evidence-not-claims (§9):
timeout/crash/missing = FAILED; skipped ≠ pass; unavailable ≠ pass;
PARTIALs recorded, never masked.