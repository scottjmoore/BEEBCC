# tile — bench notes (M6-3b, PLAN §10 graphics group)

## Root cause: CK=0000 REJECT -> FIX (M6-3b-2, 2026-12-18)
Symptom: first repeat-3 run (evidence m6-3b/m6-tile-1, 2026-12-17T23:49Z)
reported TILE-CK=0000 vs expected DBB4, checksum_ok=0/3 -> §10 REJECT
(incorrect results). Root cause found at the assembly level, NOT guessed:

- Guest bug: `tb_base()` returned an ABSOLUTE address
  `SCR_BASE + TB_R0*ROW_STRIDE` = &5800 + 640 = &5A80. But `scr[]` is
  already based at SCR_BASE (&5800), so `scr[rowbase+c]` computed
  &5800 + &5A80 + off = **&B280+** (>= &8000, outside RAM). Writes were
  lost (ROM/unused address space); checksum reads returned 0 -> CK=0000.
- MEASURED evidence (buggy b/tile.elf disassembly): pointer setup
  `ldx #$80` / `ldx #$b2` -> store pointer 0xB280; blit/checksum via
  `sta ($74),y` indirect through 0xB280. 0xB280 = 0x5800 + 0x5A80, i.e.
  SCR_BASE double-added.
- Oracle is CORRECT (not weakened): expected-gen.py models the intended
  geometry (single base add, absolute origin &5A80) and emits DBB4. The
  guest, not the oracle, was wrong. §9 honoured — checksum NOT changed to
  pass; the guest geometry was fixed instead.
- FIX: `tb_base()` now returns the SCREEN-RELATIVE OFFSET
  `TB_R0*ROW_STRIDE` (640). `scr[640+c]` -> &5800+640 = &5A80 (intended
  origin). MEASURED (fixed b/tile.elf): `ldx #$5a` -> pointer 0x5A80.
- Post-fix: TILE-CK=DBB4, checksum_ok=3/3, window 507,999 cyc (spread 0).
  Window unchanged vs the buggy run — expected: the bug altered the pointer
  VALUE, not the loop structure/cycle count (same indirect-store addressing).
- Evidence preserved (§9): failing run at m6-3b/m6-tile-1 (CK=0000, 0/3)
  left untouched; passing run in a fresh dir m6-tile-1 (CK=DBB4, 3/3). No
  overwrite (runner fresh_rid created a distinct path under EV_ROOT).

## What is measured
MODE 4 tile-map fill + scroll-lite: a 32x40-byte block (5x4 tiles of an
8x8-byte pattern) is filled each frame, then shifted up one row (31 row
copies of 40 B + last-row clear). WB_FRAMES=8 frames. Window =
TILE-BEGIN -> TILE-DONE: the frame loop only. Excluded: boot, disc I/O,
VDU 22,4 mode switch, tile-pattern setup, checksum walk (D3).

## Geometry (derived, NOT guessed)
MODE 4 screen base &5800, 40 B/row, 256 rows, 10,240 B total. Basis:
PLAN §6 ceiling table (ceiling = first excluded address = screen base;
MODE 4 capacity &5800-&1900 = 16,128 B) + &8000-&5800 = 0x2800 = 10,240 +
b-em video.c screenlen cross-check (0x2800). Row stride 40 = 10,240/256.
Workload-defined byte layout; hardware MODE 4 pixel packing / rendering
NOT claimed (direct RAM writes).

## Block / bounds
Block origin row 16 -> base &5A80; 32 rows x 40 B = 1,280 B; last address
&5A80+31*40+39 = &5F7F < &7FFF. Min block offset 640 — beyond the
marker-output cursor write zone (~0..50): robust-by-construction against
oswrch corruption (empirical confirmation in run stdout).

## Checksum
Wrapping uint16 sum over the FINAL block region (1,280 addresses,
row-major), walked AFTER the bracket (outside the window). Tile values
distinct (3k+1, k<64 -> 1..190) so the sum is position-sensitive; a sum
still cannot prove per-address fidelity in principle — position fidelity
rests on the deterministic loop + oracle. Broken/no-op fill+shift ->
mismatch -> REJECT (§10 incorrect results).

## Input / parameter
WB_FRAMES=8 (meta WB_DEFS). Tile: 8x8 bss pattern tile[k]=(3k+1)&0xFF,
filled at startup (outside window). No input fixture. WB_ITER unused
(runner passes it unconditionally; sieve precedent).

## Widths (§9)
uint16 address/accumulator arithmetic with explicit casts; uint8 tile/
screen bytes; no host-width promotion. Max address &5F7F — no wrap.

## Variance sources (labelled, D3)
- Measured machine cycles (beebjit, cycle-accurate, deterministic -> spread
  floor 0 expected).
- Branch direction: nested r/c loops (fill, shift) + frame loop; -O2
  lowering deterministic per binary — a workload property.
- Page crossings: 40 B/row; the 1,280-byte block spans 5 pages; row copies
  cross page boundaries deterministically at fixed offsets.
- I/O wait states: NONE inside the window (OSWRCH markers only at bracket
  edges — constant overhead, same protocol as fill1).
- Interrupts: MOS default policy (no bench-generated interrupts).
- WB_CYCLES_EST=0 — not derived (honest; deferred to M6-4). Estimated vs
  measured never mixed.

## Baseline comparison
New workload — baseline = first repeat-3 run (deterministic; spread
recorded). No competitor available (B-Em UNAVAILABLE per M6-2; never
fabricated).

## Adapters
- beebjit (primary): cycle surface AVAILABLE (marker bisection). Gate run
  expected rc=139 (D1 carryover: &FEE2 exit segfault, beebjit 0.9.8) ->
  marker-only validation carries; PARTIAL row, recorded (honest skip, not
  a pass).
- B-Em (secondary): SKIPPED this dispatch per brief (cycle surface
  UNAVAILABLE, M6-2 record) — BEEBCC_BENCH_NO_BEM=1 records UNAVAILABLE-
  skipped; not a pass.
