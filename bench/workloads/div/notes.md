# div — bench notes (M6-2, PLAN §10 arithmetic group)

## What is measured
WB_ITER=200 iterations of uint16 divide: a = 37*i + 11 (uint16 wrapping),
b = i + 1 (divisor 1..200 — NEVER zero, so no hidden divide-by-zero path).
Each iteration computes BOTH q = a/b and r = a%b; the compiler MAY share one
helper call (recorded from the listing). Accumulator = wrapping uint16 sum of
q + r. Window = DIV16-BEGIN → DIV16-DONE. Boot/I/O/output excluded (D3).

## Input / parameter
WB_ITER=200 (meta WB_ITER).

## Results
results = 200 divides (one (q, r) pair each).

## Checksum
Wrapping uint16 accumulator, expected 0x5807 (oracle expected-gen.py).
Token DIV16-CK=, OUTSIDE the bracket (D3).

## Widths (§9)
uint16 dividend/quotient/remainder; q fits uint16 because a <= 0xFFFF, b >= 1.
Explicit casts; no host-width promotion. b is uint16-range (i+1 <= 201) — the
"16/8-style" label refers to the quotient magnitude class, recorded honestly.

## Variance sources (labelled, D3)
- Measured machine cycles (beebjit, cycle-accurate, deterministic → spread 0).
- Branch direction: the divide helper's internal shift/test branches are
  data-dependent (quotient bits) — deterministic for the fixed fixture; a
  workload property, not noise.
- Page crossings: negligible (no large data). I/O: none in window.
- Interrupts: MOS default. WB_CYCLES_EST=0 — not derived (honest).

## Baseline comparison
New workload — baseline = first repeat-3 run (deterministic). -O matrix M6-4.

## Adapters
- beebjit: AVAILABLE; gate rc=139 expected (D1) → PARTIAL.
- B-Em: execution verification only (serial UNAVAILABLE).
