# copy1 — bench notes (M6-3a, PLAN §10 data-movement group)

## What is measured
Block copy (memcpy-style byte loop) of WB_BSZ=8192 bytes from a fixed bss
source buffer (fixture filled at startup with the crc16 pattern, OUTSIDE the
window) into a bss destination buffer. Window = COPY1-BEGIN → COPY1-DONE:
the copy loop only. Boot, disc I/O, startup fixture fill, bss zeroing and
checksum output are excluded (D3).

## Alignment variant (§10 alignment sensitivity)
WB_OFF=1: src/dst accessed at base+N (relative alignment preserved; absolute
page phase shifted). This directory: WB_OFF=1 (aligned variant: 0; offset
variants: 1, 3). Sensitivity = MEASURED cycle deltas between the three
directories under identical settings — never assumed. Buffer bases are
compiler-placed (no explicit alignment directive; the in-repo build surface
exposes no absolute-address listing — recorded honestly; the runtime offset
is the controlled axis).

## Input / parameter
WB_BSZ=8192, WB_OFF=1 (meta WB_DEFS; WB_ITER unused — runner passes it
unconditionally, sieve precedent). src fixture formula (0x5C + 13*i +
7*(i>>8)) & 0xFF over the FULL BSZ+4 range so every variant's range is
defined.

## Results (cycles-per-byte denominator)
results = 8192 bytes copied.

## Checksum
Wrapping uint16 sum of dst[off..off+BSZ-1] after the copy; expected 0xCKPH
(oracle expected-gen.py N, run command recorded in meta). Token COPY1-CK=,
OUTSIDE the bracket (D3). Fidelity: the sum verifies multiset/count/value;
intra-region POSITION fidelity rests on the deterministic loop + oracle
(a plain sum is position-blind — recorded honestly). Copy identity: the dst
range holds exactly the src-range bytes.

## Widths (§9)
uint16 indices/accumulator with explicit casts; uint8 bytes. Intermediate
uint16 wraps in the fixture formula CANNOT change the low byte (65536 % 256
== 0) -> guest and oracle agree exactly (wrap-invariance argument).

## Variance sources (labelled, D3)
- Measured machine cycles (beebjit, cycle-accurate, deterministic → spread 0).
- Branch direction: loop-control branch only; per-variant -O2 lowering may
  differ (addressing shapes) — deterministic per binary, a workload property.
- Page crossings: an 8192-byte span crosses 31-32 page boundaries; crossing
  phase depends on WB_OFF — deterministic per variant; this IS the measured
  alignment axis, not noise.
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
