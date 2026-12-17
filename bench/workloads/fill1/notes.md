# fill1 — bench notes (M6-3a, PLAN §10 data-movement group)

## What is measured
Block fill (memset-style constant stores) of WB_BSZ=8192 bytes of 0xA5 into
a bss destination buffer (zeroed at startup by .init.200 — OUTSIDE the
window). Window = FILL1-BEGIN → FILL1-DONE: the fill loop only. Boot, disc
I/O, startup bss zeroing and checksum output are excluded (D3).

## Alignment variant (§10 alignment sensitivity)
WB_OFF=1: dst accessed at base+N (absolute page phase shifted; relative
alignment is moot — single buffer). This directory: WB_OFF=1 (aligned
variant: 0; offset variant: 1). Sensitivity = MEASURED cycle delta between
the two directories under identical settings — never assumed. Buffer base is
compiler-placed (no explicit alignment directive; the in-repo build surface
exposes no absolute-address listing — recorded honestly; the runtime offset
is the controlled axis).

## Input / parameter
WB_BSZ=8192, WB_OFF=1 (meta WB_DEFS; WB_ITER unused — runner passes it
unconditionally, sieve precedent). FILLVAL=0xA5 (constant, recorded in
source + meta + this file). No input fixture: dst starts zeroed (bss).

## Results (cycles-per-byte denominator)
results = 8192 constant stores.

## Checksum
Wrapping uint16 sum of dst[off..off+BSZ-1] after the fill = (8192 * 0xA5) &
0xFFFF = 0xA000 (oracle expected-gen.py N, closed-form cross-checked).
Token FILL1-CK=, OUTSIDE the bracket (D3). HONESTY NOTE: for a UNIFORM fill
the sum is variant-independent by construction and verifies count/value, NOT
exact positions (a position error keeping the multiset intact is undetectable
by the sum — recorded; position fidelity rests on the deterministic loop +
oracle). A broken/no-op fill yields sum 0 -> REJECT (§10 incorrect results).

## Widths (§9)
uint16 index/accumulator with explicit casts; uint8 bytes; no host-width
promotion. i + WB_OFF <= 8195 — no wrap.

## Variance sources (labelled, D3)
- Measured machine cycles (beebjit, cycle-accurate, deterministic → spread 0).
- Branch direction: loop-control branch only; per-variant -O2 lowering may
  differ — deterministic per binary, a workload property.
- Page crossings: an 8192-byte span (= exactly 32 pages) crosses 31 interior
  boundaries for ANY start phase — crossing COUNT is phase-invariant at this
  size; if measured deltas are 0, that is the explanation (not a null result
  by accident). Recorded before running; measured outcome compared after.
- I/O wait states: NONE inside the window (OSWRCH only outside the bracket).
- Interrupts: MOS default policy (no bench-generated interrupts).
- WB_CYCLES_EST=0 — not derived (honest; est derivation deferred to M6-4).
  Estimated vs measured never mixed.

## Baseline comparison
New workloads — baseline = first repeat-3 run (deterministic). Like-for-like
comparison axis = the alignment variants (identical algorithm, widths,
settings). -O matrix = M6-4 (do NOT compare against the -O0 probe).

## Adapters
- beebjit (primary): cycle surface AVAILABLE (marker bisection). Gate run
  expected rc=139 (D1 carryover: &FEE2 exit segfault, beebjit 0.9.8) →
  marker-only validation carries; PARTIAL row, recorded.
- B-Em (secondary): SKIPPED this dispatch per brief (cycle surface
  UNAVAILABLE, M6-2 record) — runner knob BEEBCC_BENCH_NO_BEM=1 records
  UNAVAILABLE-skipped; not a pass.
