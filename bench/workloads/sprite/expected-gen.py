#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/sprite/sprite.c.

Reproduces the guest EXACTLY: same frame count, same move path
(dest = &3000 + (4+f)*80 + (4+2f)), same 16x16 pattern (spr[k]=k&0xFF),
same last-write-wins write order, same checksum walk order, same uint16
wrapping (explicit & 0xFFFF — no host-width promotion; PLAN §9).

Checksum = wrapping uint16 sum over the walk (frame-major, r, c) reading
FINAL (last-write-wins) screen values at the blitted addresses. Frames
overlap (sprite 16 cols wide, +2 cols/frame), so overlaps resolve to the
later frame's write — mirrored by the simulated memory dict.

Run:  python3 bench/workloads/sprite/expected-gen.py
Emits WB_CKS_EXPECT (hex4). Determinism: re-running gives identical output.
"""

SCR_BASE = 0x3000     # MODE 2 screen base (PLAN §6 ceiling derivation)
STRIDE   = 80         # 80 B/row (20,480 B / 256 rows)
SPR_R    = 16
SPR_C    = 16
FRAMES   = 16         # WB_FRAMES — MUST match meta WB_DEFS

# Pattern: spr[k] = k & 0xFF (guest fills bss with a 0..255 ramp).
spr = [k & 0xFF for k in range(SPR_R * SPR_C)]

def dest(f):
    return SCR_BASE + (4 + f) * STRIDE + (4 + 2 * f)

# Simulate the blits in exact guest order (last-write-wins).
mem = {}
writes = 0
for f in range(FRAMES):
    d = dest(f)
    for r in range(SPR_R):
        rowbase = d + r * STRIDE
        for c in range(SPR_C):
            mem[rowbase + c] = spr[r * SPR_C + c]
            writes += 1

# Bounds self-check: every blitted address inside the MODE 2 screen.
for a in mem:
    assert SCR_BASE <= a < 0x8000, f"address {a:#x} outside MODE 2 screen"

# Checksum walk — mirrors sprite.c's post-bracket walk exactly.
s = 0
for f in range(FRAMES):
    d = dest(f)
    for r in range(SPR_R):
        rowbase = d + r * STRIDE
        for c in range(SPR_C):
            s = (s + mem[rowbase + c]) & 0xFFFF

assert writes == FRAMES * SPR_R * SPR_C == 4096
print(f"WB_CKS_EXPECT={s:04X}")
print(f"# distinct addresses: {len(mem)} of {writes} writes "
      f"(overlap: {writes - len(mem)} re-writes)")
