#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/mandel/mandel.c.

Mirrors the guest loop EXACTLY (including the break-before-increment
escape check). Explicit target-width semantics (PLAN §9):
  - coordinates: int16_t 8.8 fixed point (value V represents V/256)
  - intermediates: int32_t (bounded — asserted below; no overflow)
  - signed >> is ARITHMETIC: Python >> floors, identical to llvm's asr
  - checksum: uint16 sum of iteration counts (<= GRID^2 * MAXIT, no wrap
    at these parameters, but masked anyway for explicitness)
Fixed-point arithmetic only — NO floats, no host-dependent values.

Run:  python3 bench/workloads/mandel/expected-gen.py
"""

GRID = 8     # WB_GRID — MUST match meta (WB_DEFS -DWB_GRID=8)
MAXIT = 16   # WB_MAXIT — MUST match meta (WB_DEFS -DWB_MAXIT=16)

def u16(v):
    return v & 0xFFFF

total = 0
iters_seen = []
for j in range(GRID):
    cy = u16(-512 + 128 * j)
    if cy >= 0x8000:          # int16 range check (all values are small/negative)
        cy -= 0x10000
    for i in range(GRID):
        cx = u16(-512 + 128 * i)
        if cx >= 0x8000:
            cx -= 0x10000
        x = 0
        y = 0
        it = 0
        while it < MAXIT:
            x2 = x * x                    # int32 intermediate
            y2 = y * y
            assert -2**31 <= x2 + y2 < 2**31, "int32 overflow"
            if x2 + y2 > 262144:          # |z|^2 > 4.0 (4 << 16)
                break
            it += 1
            xy = x * y
            assert -2**31 <= (x2 - y2) >> 8 and (x2 - y2) >> 8 < 2**31
            nx = ((x2 - y2) >> 8) + cx    # arithmetic shift (Python floors)
            ny = ((xy >> 7) + cy)         # 2xy >> 8 == xy >> 7
            assert -2**15 <= nx < 2**15 and -2**15 <= ny < 2**15, "int16 coord overflow"
            x, y = nx, ny
        iters_seen.append(it)
        total = u16(total + it)

print("WB_CKS_EXPECT=%04X" % total)
print("WB_RESULTS=%d" % (GRID * GRID))    # grid points
print("WB_TOTAL_ITERS=%d" % sum(iters_seen))
print("WB_GRID=%d" % GRID)
print("WB_MAXIT=%d" % MAXIT)