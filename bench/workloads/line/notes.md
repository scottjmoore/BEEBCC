# line — bench notes (M6-3b, PLAN §10 graphics group)

## What is measured
MODE 2 1bpp Bresenham line drawing: a FIXED set of 10 lines (predefined
endpoints covering both major axes, both slope signs, and the diagonal edge
cases) drawn with integer Bresenham into a 640x256 1bpp framebuffer, for
WB_FRAMES=8 frames. Window = LINE-BEGIN -> LINE-DONE: the per-frame line-draw
loop only. Excluded: boot, disc I/O, VDU 22,2 mode switch, framebuffer clear,
checksum walk (D3).

## MODE choice (recorded per brief)
MODE 2 selected — the leading recommendation for a line-drawing workload:
- Native 640x256 1bpp mode (highest resolution; 1 bit/pixel is the classic
  line-drawing framebuffer).
- Screen geometry &3000 / 80 B/row / 256 rows / 20,480 B is INDEPENDENTLY
  VALIDATED by the sprite workload PASS (same base/stride, M6-3b evidence).
- Bit-level plotting (set bit x&7 of byte y*80 + x>>3) is a genuine 1bpp
  workload — distinct from sprite's byte-copy and tile's byte-fill, so the
  Bresenham stepping + bit-set is the measured compute.
CAVEAT (honest): the bit order within each byte is WORKLOAD-DEFINED; hardware
MODE 2 pixel packing / VDU rendering is NOT claimed (direct RAM writes, not
PLOT — sprite/tile precedent). The "640x256" grid is the workload's pixel
coordinate system derived from the MODE 2 screen geometry.

## Geometry (derived, NOT guessed)
MODE 2 screen base &3000, 80 B/row, 256 rows, 20,480 B total. Basis:
PLAN §6 ceiling table (ceiling = first excluded address = screen base;
MODE 2 capacity &3000-&1900 ... validated by sprite PASS) + &8000-&3000 =
0x5000 = 20,480 + b-em video.c screenlen cross-check (0x5000). Row stride
80 = 20,480/256. Pixel grid 640x256: each screen byte = 8 horizontal pixels
(x>>3 = byte col 0..79, x&7 = bit 0..7).

## Move path / bounds
Line endpoints: x in 5..635 (< 640), y in 5..250 (>= 1, <= 255). Bresenham
steps stay within the endpoint bounding box, so every plotted pixel is inside
the 640x256 grid. Max screen address = &3000 + 255*80 + 79 = &7FFF < &8000 —
no uint16 wrap, inside the MODE 2 screen. All y >= 1 keeps every line clear of
screen-byte offsets 0..50 (the marker-output cursor write zone; sprite/tile
robustness precedent). OR plotting is idempotent, so re-drawing the fixed set
each frame leaves the same final bytes — the WORK (Bresenham + bit-set) is
still genuinely repeated per frame, which is what the window measures.

## Checksum
Wrapping uint16 sum over the FINAL 20,480-byte framebuffer (row-major), walked
AFTER the bracket (outside the window). Framebuffer cleared at startup
(outside window) so the final state is the OR of the drawn lines —
deterministic and oracle-matchable. OR is position-sensitive (a shifted/omitted
line changes which bytes have which bits set -> sum mismatch). A sum still
cannot prove per-bit fidelity in principle — fidelity rests on the
deterministic loop + oracle. Broken/no-op drawing -> empty framebuffer ->
checksum 0 -> REJECT (§10 incorrect results); the oracle asserts non-empty.

## Input / parameter
WB_FRAMES=8 (meta WB_DEFS). Fixed line set hardcoded in line.c (rodata), mirrored
identically in expected-gen.py. No runtime input fixture. WB_ITER unused (runner
passes it unconditionally; sieve precedent).

## Widths (§9)
uint16 screen offsets/addresses (max &7FFF, no wrap); int16 Bresenham err/dx/dy
— BOUNDED: |err| <= max(|dx|,|dy|) <= 639, so 2*err <= 1278 fits int16 (no
16-bit overflow; oracle asserts this); uint8 framebuffer bytes; explicit casts,
no host-width promotion.

## Variance sources (labelled, D3)
- Measured machine cycles (beebjit, cycle-accurate, deterministic -> spread
  floor 0 expected).
- Branch direction: Bresenham error-term comparisons (e2 > -ey, e2 < ex) vary
  per line/octant; the nested plot/step loops + frame loop are deterministic
  per binary — a workload property, not run-to-run noise.
- Page crossings: 80 B/row; lines span many pages; crossing counts are fixed
  by the deterministic endpoint set.
- I/O wait states: NONE inside the window (OSWRCH markers only at bracket
  edges — constant overhead, same protocol as sprite/tile).
- Interrupts: MOS default policy (no bench-generated interrupts).
- WB_CYCLES_EST=0 — not derived (honest; deferred to M6-4). Estimated vs
  measured never mixed.

## Baseline comparison
New workload — baseline = first repeat-3 run (deterministic; spread recorded).
No competitor available (B-Em UNAVAILABLE per M6-2; never fabricated).

## Adapters
- beebjit (primary): cycle surface AVAILABLE (marker bisection). Gate run
  expected rc=139 (D1 carryover: &FEE2 exit segfault, beebjit 0.9.8) ->
  marker-only validation carries; PARTIAL row, recorded (honest skip, not
  a pass).
- B-Em (secondary): SKIPPED this dispatch per brief (cycle surface
  UNAVAILABLE, M6-2 record) — BEEBCC_BENCH_NO_BEM=1 records UNAVAILABLE-
  skipped; not a pass.