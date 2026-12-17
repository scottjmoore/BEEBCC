# mandel — bench notes (M6-2, PLAN §10 arithmetic group)

## What is measured
Fixed-point Mandelbrot: 8x8 grid over the real/imaginary ranges [-2.0, 1.5]
step 0.5 (cx_i = -512 + 128*i, cy_j = -512 + 128*j in 8.8 units), MAXIT=16
cap per point, escape radius |z|^2 > 4.0 (product units 262144 = 4 << 16).
Window = MANDEL-BEGIN → MANDEL-DONE: the grid loop only (D3).

## FIXED-POINT CHOICE (recorded, like-for-like requirement)
8.8 fixed point: coordinates int16_t (value V represents V/256); squares and
products use EXPLICIT int32_t intermediates (a square near the escape radius
cannot fit 16 bits — the 32-bit width is part of the workload definition and
is mirrored by the oracle). Signed >> is ARITHMETIC (llvm asr; Python >>
floors — identical). NO floats anywhere (guest or oracle).

## Input / parameter
WB_GRID=8, WB_MAXIT=16 (meta WB_DEFS). 64 grid points.

## Results
results = 64 grid points. Oracle total iterations = 289 (recorded for M6-4).

## Checksum
Wrapping uint16 sum of per-point iteration counts, expected 0x0121 (289 =
0x0121 — no wrap at these parameters, masked anyway). Token MANDEL-CK=,
OUTSIDE the bracket (D3).

## Widths / bounds (§9)
int16 coords, int32 intermediates, uint16 counters. Bounds asserted by the
oracle: at the escape check s2 <= 262144 → |x|,|y| <= 512; after an update
|x| <= 512^2>>8 + 512 = 1536 → squares <= 2,359,296 < 2^31 — no int32
overflow; coords stay within int16 (asserted).

## Variance sources (labelled, D3)
- Measured machine cycles (beebjit, cycle-accurate, deterministic → spread 0).
- Branch direction: escape test is data-dependent per point — deterministic
  for the fixed grid; workload property, not noise.
- Page crossings: negligible (no large data). I/O: none in window.
- Interrupts: MOS default. WB_CYCLES_EST=0 — not derived (honest).

## Baseline comparison
New workload — baseline = first repeat-3 run (deterministic). -O matrix M6-4.

## Adapters
- beebjit: AVAILABLE; gate rc=139 expected (D1) → PARTIAL.
- B-Em: execution verification only (serial UNAVAILABLE).
