# ptrwalk — bench notes (M6-3a, PLAN §10 data-movement group)

## What is measured
Pointer traversal of a fixed 256-node chain (node = {uint16 val; node *next}).
Chain built at startup OUTSIDE the window (STEP-step cyclic order; values
i*37+11). Window = PTRWALK-BEGIN → PTRWALK-DONE: the do-while walk only
(accumulate val, follow next, terminate on head revisit). Boot, disc I/O,
startup chain build and checksum output are excluded (D3).

## Input / parameter
WB_NODES=256, WB_STEP=7 (meta WB_DEFS; WB_ITER unused — runner passes it
unconditionally, sieve precedent). STEP coprime with NODES (gcd(7,256)=1)
-> single full cycle over all nodes (oracle asserts). Deterministic; no
randomness, no host input.

## Results (cycles-per-node denominator)
results = 256 nodes = 256 hops. ONE hop per node -> cycles/node == cycles/hop
by construction (noted, not separately measured — "per hop if cheap": they
are the same number here, so no separate surface exists).

## Checksum
Wrapping uint16 sum of visited node values; expected 0x7880 (oracle
expected-gen.py; self-checked: full cycle, every node once, walk sum ==
independent direct sum). Token PTRWALK-CK=, OUTSIDE the bracket (D3).
Failure modes are honest: broken chain (missing/duplicate node) -> wrong sum
-> REJECT (§10 incorrect results); infinite walk -> -cycles budget stops it
-> timeout FAIL (§9: timeout = failed run, kept in evidence).

## Alignment
Node array is bss, compiler-placed (4 B/node: val + 16-bit pointer). No
alignment axis declared for this workload (§10 alignment sensitivity applies
to the copy/fill group); the pointer array is stride-4, so node k sits at
base+4k — page phase is fixed by the binary. Recorded so the field is never
silently empty.

## Widths (§9)
uint16 values/pointers/accumulator, explicit casts; no host-width promotion.
i*37+11 <= 9446 — no uint16 wrap. Pointer comparison is 16-bit equality
(head revisit).

## Variance sources (labelled, D3)
- Measured machine cycles (beebjit, cycle-accurate, deterministic → spread 0).
- Branch direction: loop-exit branch taken once at the end; the per-node
  path is branch-free (load + add + hop) — low branch variance.
- Page crossings: node stride 4 -> a crossing every 64 nodes, deterministic
  per binary; workload property, not noise.
- I/O wait states: NONE inside the window (OSWRCH only outside the bracket).
- Interrupts: MOS default policy (no bench-generated interrupts).
- WB_CYCLES_EST=0 — not derived (honest; est derivation deferred to M6-4).
  Estimated vs measured never mixed.

## Baseline comparison
New workload — baseline = first repeat-3 run (deterministic). No prior
ptrwalk baseline exists in-repo. -O matrix = M6-4 (do NOT compare against
the -O0 probe).

## Adapters
- beebjit (primary): cycle surface AVAILABLE (marker bisection). Gate run
  expected rc=139 (D1 carryover: &FEE2 exit segfault, beebjit 0.9.8) →
  marker-only validation carries; PARTIAL row, recorded.
- B-Em (secondary): SKIPPED this dispatch per brief (cycle surface
  UNAVAILABLE, M6-2 record) — runner knob BEEBCC_BENCH_NO_BEM=1 records
  UNAVAILABLE-skipped; not a pass.
