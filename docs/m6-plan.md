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