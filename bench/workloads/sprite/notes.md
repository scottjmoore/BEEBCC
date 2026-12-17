# sprite — bench notes (M6-3b, PLAN §10 graphics group)

## What is measured
MODE 2 sprite blit: a fixed 16x16-byte pattern copied to screen RAM at a
moving destination, WB_FRAMES=16 frames (+1 row, +2 cols per frame).
Window = SPRITE-BEGIN -> SPRITE-DONE: the blit loop only. Excluded: boot,
disc I/O, VDU 22,2 mode switch, pattern setup, checksum walk (D3).

## Geometry (derived, NOT guessed)
MODE 2 screen base &3000, 80 B/row, 256 rows, 20,480 B total. Basis:
PLAN §6 ceiling table (ceiling = first excluded address = screen base;
verified MODE 2 capacity 5,888 B = &3000-&1900 = M4 sprite-demo measured
ceiling) + b-em video.c screenlen cross-check (0x5000 = 20,480). Row stride
80 = 20,480/256 (robust to the 1bpp packing question). Workload-defined
pixel packing: each sprite byte = one screen byte; hardware byte order /
VDU rendering NOT claimed (direct RAM writes, not PLOT).

## Move path / bounds
Frame f: top-left (row 4+f, col 4+2f); max row 4+15+15=34 < 256, max col
4+30+15=49 < 80; max address &3000+34*80+49 = &3AD1 < &7FFF. Frames
overlap (16 cols wide, +2/frame) — checksum reads FINAL values
(last-write-wins); oracle mirrors the write order exactly.

## Checksum
Wrapping uint16 sum over the blitted-address walk (frame-major), walked
AFTER the bracket (outside the window). Unlike fill1's uniform fill, this
sum IS position-sensitive (ramp values distinct; overlaps resolve to the
later write) — but a sum still cannot prove per-address fidelity (collisions
possible in principle); position fidelity rests on the deterministic loop +
oracle. Min blitted offset 324 — far beyond the marker-output cursor write
zone (offsets ~0..50), so oswrch traffic cannot corrupt the checksum region
(robust-by-construction; empirical confirmation in the run stdout).
Broken/no-op blit -> sum 0 -> REJECT (§10 incorrect results).

## Input / parameter
WB_FRAMES=16 (meta WB_DEFS). Pattern: 16x16 bss ramp spr[k]=k&0xFF, filled
at startup (outside window). No input fixture. WB_ITER unused (runner passes
it unconditionally; sieve precedent).

## Widths (§9)
uint16 address/accumulator arithmetic with explicit casts; uint8 pattern/
screen bytes; no host-width promotion. Max address &3AD1 — no wrap.

## Variance sources (labelled, D3)
- Measured machine cycles (beebjit, cycle-accurate, deterministic -> spread
  floor 0 expected).
- Branch direction: nested r/c loops + frame loop; -O2 lowering deterministic
  per binary — a workload property.
- Page crossings: dest advances +84 B/frame; row writes cross page
  boundaries at row ends (80 B/row < 256 B page — every row crosses or
  aligns with page boundaries); crossing count deterministic per path.
- I/O wait states: NONE inside the window (OSWRCH markers only at bracket
  edges — constant overhead, same protocol as fill1).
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
