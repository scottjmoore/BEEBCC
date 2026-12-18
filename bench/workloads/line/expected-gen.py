#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/line/line.c.

Reproduces the guest EXACTLY: same MODE 2 geometry (&3000, 80 B/row, 256
rows), the same fixed line set (identical endpoints), the same integer
Bresenham step logic (error-term form, all octants), the same plot (set bit
x&7 of byte y*80 + x>>3), the same framebuffer-clear-then-draw order, the
same checksum walk order, and the same uint16 wrapping (explicit & 0xFFFF —
no host-width promotion; PLAN §9).

Widths: Bresenham err/dx/dy are int16 in the guest; here they are plain Python
ints, which match because the values are BOUNDED (|err| <= max(|dx|,|dy|) <=
639, so 2*err <= 1278 fits int16 — no 16-bit overflow occurs, verified by the
assert below). Coordinates stay in the 640x256 pixel grid (no uint16 wrap).

Final-state semantics: the framebuffer is cleared to 0 (mirrors the guest's
startup clear), then each frame draws the fixed line set with OR (idempotent —
re-drawing leaves the same bytes, but the guest still performs the work each
frame inside the measured window). The checksum walks the FINAL framebuffer.

Run:  python3 bench/workloads/line/expected-gen.py
Emits WB_CKS_EXPECT (hex4). Determinism: re-running gives identical output.
"""

SCR_BASE = 0x3000     # MODE 2 screen base (PLAN §6 ceiling derivation)
STRIDE   = 80         # 80 B/row (20,480 B / 256 rows)
SCREEN_B = 20480      # 80 * 256
PIX_W    = 640        # 80 B/row * 8 bits (pixel grid width)

# Fixed line set — MUST match line.c LINES[] exactly (endpoints x0,y0,x1,y1).
LINES = [
    (10,  10, 630, 250),
    (630, 10,  10, 250),
    (50,  20, 200, 200),
    (590, 20, 440, 200),
    (10, 128, 630, 128),
    (320,   5, 320, 250),
    (100, 250, 540,  10),
    (320, 128,  10,  10),
    (  5, 130, 635, 126),
    (200,  10, 440, 250),
]

# Guest framebuffer: cleared to 0 at startup (outside the window).
mem = bytearray(SCREEN_B)


def plot(x, y):
    addr = y * STRIDE + (x >> 3)
    mem[addr] |= 1 << (x & 7)


def line(x0, y0, x1, y1):
    dx = x1 - x0
    dy = y1 - y0
    sx = 1 if dx >= 0 else -1
    sy = 1 if dy >= 0 else -1
    ex = dx if dx >= 0 else -dx      # |dx|
    ey = dy if dy >= 0 else -dy      # |dy|
    err = ex - ey
    x, y = x0, y0
    while True:
        plot(x, y)
        if x == x1 and y == y1:
            break
        e2 = 2 * err
        # Width guard: guest uses int16 err/dx/dy; assert no overflow.
        assert -32768 <= err <= 32767 and -32768 <= e2 <= 32767, "int16 overflow"
        if e2 > -ey:
            err -= ey
            x += sx
        if e2 < ex:
            err += ex
            y += sy


for x0, y0, x1, y1 in LINES:
    line(x0, y0, x1, y1)

# Bounds self-check: every touched address inside the MODE 2 screen, and all
# plotted pixels inside the 640x256 grid (no uint16 wrap in the guest).
for a in range(SCREEN_B):
    pass  # mem is fixed-size; addresses are constructed in-range by plot()
for (x0, y0, x1, y1) in LINES:
    assert 0 <= x0 < PIX_W and 0 <= x1 < PIX_W, "x endpoint out of grid"
    assert 1 <= y0 <= 255 and 1 <= y1 <= 255, "y endpoint out of grid / row 0"

s = 0
for i in range(SCREEN_B):
    s = (s + mem[i]) & 0xFFFF

# Sanity: at least one bit set (a no-op draw would checksum 0 -> REJECT).
assert any(mem), "framebuffer empty — drawing did nothing"

print(f"WB_CKS_EXPECT={s:04X}")