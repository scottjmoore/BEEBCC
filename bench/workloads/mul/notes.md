# mul — bench notes (M6-2, PLAN §10 arithmetic group)

## What is measured
WB_ITER=256 iterations of uint16 16x16 multiply with a FIXED deterministic
operand pattern: a = 7*i + 3, b = 13*i + 5 (uint16 wrapping, explicit casts).
Accumulator = wrapping uint16 sum of products. Window = MUL16-BEGIN →
MUL16-DONE: the loop only. Boot/I/O/startup/output excluded (D3).

## Input / parameter
WB_ITER=256 (meta WB_ITER; no extra WB_DEFS). Operands derived from i inside
the window — the multiply work is what is measured.

## Results
results = 256 multiplies.

## Checksum
Wrapping uint16 accumulator, expected 0xCE80 (oracle expected-gen.py, explicit
& 0xFFFF). Token MUL16-CK=, OUTSIDE the bracket (D3).

## Widths (§9)
uint16 operands/product/accumulator; explicit casts everywhere; no host-width
promotion. Note: a*b in uint16 keeps the low 16 bits (wrapping) — that is the
recorded semantic, mirrored by the oracle.

## Helper bytes metric
The compiler-generated 16x16 multiply (runtime helper vs inline sequence) is
recorded from the linked listing (helper bytes) in the measurement log —
like-for-like across variants requires the SAME algorithm/widths (this is the
only 16x16-mul workload in the group, so no cross-variant comparison yet).

## Variance sources (labelled, D3)
- Measured machine cycles (beebjit, cycle-accurate, deterministic → spread 0).
- Branch direction: none data-dependent in this loop (fixed pattern, no
  branches inside the body except loop control) — low branch variance.
- Page crossings: loop is code+stack only, no large data — negligible.
- I/O wait states: NONE inside the window. Interrupts: MOS default.
- WB_CYCLES_EST=0 — not derived (honest).

## Baseline comparison
New workload — baseline = first repeat-3 run (deterministic). -O matrix M6-4.

## Adapters
- beebjit: AVAILABLE; gate rc=139 expected (D1) → PARTIAL.
- B-Em: execution verification only (serial UNAVAILABLE).
