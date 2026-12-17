# sort — bench notes (M6-3a, PLAN §10 data-movement group)

## What is measured
Insertion sort of WB_N=64 uint16 elements. Input: deterministic guest-side
LCG (seed 0x1234; x = (x*3141 + 1597) & 0xFFFF), filled at startup OUTSIDE
the window; the off-target oracle reproduces it EXACTLY (brief requirement —
same seed/constants/masking/loop structure). Window = SORT-BEGIN → SORT-DONE:
the sort loop only. Boot, disc I/O, startup LCG fill and checksum output are
excluded (D3).

## Input / parameter
WB_N=64 (meta WB_DEFS; WB_ITER unused — runner passes it unconditionally,
sieve precedent). LCG seed 0x1234, A=3141, C=1597 — recorded in source,
meta context and oracle; deterministic, no host input, no randomness.

## Results (cycles-per-element denominator)
results = 64 elements sorted. Counts (in the checksum): cmp = value
comparisons performed (each shift-loop iteration INCLUDING the final failing
one; the j==0 exit performs NO value comparison — mirrored exactly),
swp = element shifts. Counters are workload properties (the metric requires
them); their small per-iteration cost is part of the measured window —
recorded, not subtracted.

## Checksum
hex8 TWO-FIELD token: SORT-CK=(cmp hex4)(swp hex4); expected value from
expected-gen.py (oracle also asserts the result is sorted). The runner grep
"SORT-CK=<WB_CKS_EXPECT>" stays EXACT (emitted token = prefix + 8 hex + \r;
no prefix ambiguity). Both fields are order-sensitive: a broken sort changes
the counts -> REJECT (§10 incorrect results).

## Widths (§9)
uint16 elements/indices/counters, explicit casts; LCG intermediate wraps mod
2^16 with EXPLICIT & 0xFFFF (guest and oracle identical). No host-width
promotion. cmp/swp bounded by N(N-1)/2 = 2016 for N=64 (oracle asserts).

## Variance sources (labelled, D3)
- Measured machine cycles (beebjit, cycle-accurate, deterministic → spread 0).
- Branch direction: DATA-DEPENDENT branches inside the sort (compare result,
  shift-loop exit) — deterministic for a fixed binary/input (a workload
  property, not noise); the LCG fixture fixes the branch pattern exactly.
- Page crossings: arr is 128 B (one page span + alignment) — negligible and
  deterministic.
- I/O wait states: NONE inside the window (OSWRCH only outside the bracket).
- Interrupts: MOS default policy (no bench-generated interrupts).
- WB_CYCLES_EST=0 — not derived (honest; est derivation deferred to M6-4).
  Estimated vs measured never mixed.

## Baseline comparison
New workload — baseline = first repeat-3 run (deterministic). Like-for-like
across future variants requires the SAME algorithm, input fixture and
widths. -O matrix = M6-4 (do NOT compare against the -O0 probe).

## Adapters
- beebjit (primary): cycle surface AVAILABLE (marker bisection). Gate run
  expected rc=139 (D1 carryover: &FEE2 exit segfault, beebjit 0.9.8) →
  marker-only validation carries; PARTIAL row, recorded.
- B-Em (secondary): SKIPPED this dispatch per brief (cycle surface
  UNAVAILABLE, M6-2 record) — runner knob BEEBCC_BENCH_NO_BEM=1 records
  UNAVAILABLE-skipped; not a pass.
