#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/tile/tile.c.

Reproduces the guest EXACTLY: same frame count, same block origin (&5800 +
16*40), same tile pattern ((k*3+1)&0xFF), same fill -> shift-up-per-frame
order, same last-row zeroing, same checksum walk order, same uint16 wrapping
(explicit & 0xFFFF — no host-width promotion; PLAN §9).

Final-state semantics: per frame the block is refilled, then shifted up one
row (forward copy — each source row is read before it is overwritten), then
the last row is zeroed. The checksum walks the FINAL block region.

Run:  python3 bench/workloads/tile/expected-gen.py
Emits WB_CKS_EXPECT (hex4). Determinism: re-running gives identical output.
"""

SCR_BASE = 0x5800     # MODE 4 screen base (PLAN §6 ceiling derivation)
STRIDE   = 40         # 40 B/row (10,240 B / 256 rows)
TB_ROWS  = 32
TB_COLS  = 40
TB_R0    = 16
TILE_W   = 8
TILE_H   = 8
FRAMES   = 8          # WB_FRAMES — MUST match meta WB_DEFS

tile = [(k * 3 + 1) & 0xFF for k in range(TILE_W * TILE_H)]
base = SCR_BASE + TB_R0 * STRIDE

mem = {}
for f in range(FRAMES):
    # fill_block
    for r in range(TB_ROWS):
        for c in range(TB_COLS):
            mem[base + r * STRIDE + c] = tile[(r % TILE_H) * TILE_W + (c % TILE_W)]
    # shift_up (forward copy — read-before-overwrite semantics)
    for r in range(TB_ROWS - 1):
        for c in range(TB_COLS):
            mem[base + r * STRIDE + c] = mem[base + (r + 1) * STRIDE + c]
    for c in range(TB_COLS):
        mem[base + (TB_ROWS - 1) * STRIDE + c] = 0

# Bounds self-check: every address inside the MODE 4 screen.
for a in mem:
    assert SCR_BASE <= a < 0x8000, f"address {a:#x} outside MODE 4 screen"
assert len(mem) == TB_ROWS * TB_COLS == 1280

s = 0
for r in range(TB_ROWS):
    for c in range(TB_COLS):
        s = (s + mem[base + r * STRIDE + c]) & 0xFFFF

print(f"WB_CKS_EXPECT={s:04X}")
