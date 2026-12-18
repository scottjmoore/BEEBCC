#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/scroll/scroll.c.

Reproduces the guest EXACTLY: MODE 7 page geometry (&7C00, 40 B/row stride,
25 rows x 32 chars, 1,000 B footprint), the same deterministic pattern fill
('A' + i % 26), the same scroll_up (24 strided row copies of 32 chars +
bottom-row fill 0x20), the same total scroll count (WB_FRAMES * WB_SCROLLS
= 16), and the same checksum walk region (rows 0..8 + 11..24; rows 9..10
excluded — MEASURED marker-glyph zone per the m6-scroll-probe chunk
evidence; the probe replicated the emission traffic and 30/31 chunks
matched this oracle's model exactly).

Widths (§9): guest offsets are uint16 (max 999 — no wrap); pattern/fill
bytes uint8; the checksum is a wrapping uint16 sum (explicit & 0xFFFF — no
host-width promotion, PLAN §9). Python ints mirror the guest because every
value is bounded: offsets < 1,000; bytes <= 0xFF; partial sums < 920*255
< 65,536 * ... (wrap only via the explicit mask, guest and oracle agree).

Run:  python3 bench/workloads/scroll/expected-gen.py
Emits WB_CKS_EXPECT (hex4). Determinism: re-running gives identical output.
"""

SCR_STRIDE = 40      # 40 B/row (M1 B-Em evidence: observed text offsets
                     # &7D18/&7D40/&7D68/&7D90 all 40-byte multiples from
                     # &7C00; 32 fails 3/4, >=80 fails all)
N_ROWS     = 25      # 25 teletext rows
ROW_CH     = 32      # 32 chars per row
PAGE_B     = N_ROWS * SCR_STRIDE   # 1,000 B page footprint
FILL       = 0x20    # bottom-row fill (space)

WB_FRAMES  = 4       # MUST match meta WB_DEFS
WB_SCROLLS = 4       # MUST match meta WB_DEFS (N fixed there)
TOTAL      = WB_FRAMES * WB_SCROLLS          # 16 scrolls

# Guest page (offsets from &7C00): pattern fill, then TOTAL scrolls.
mem = bytearray(1024)            # full &7C00-&7FFF window; only [0,PAGE_B)
for i in range(PAGE_B):          #     is written by the workload
    mem[i] = (0x41 + i % 26) & 0xFF        # 'A' + (i % 26)

for _t in range(TOTAL):
    for r in range(N_ROWS - 1):             # rows 1..24 -> rows 0..23
        for c in range(ROW_CH):
            mem[r * SCR_STRIDE + c] = mem[(r + 1) * SCR_STRIDE + c]
    for c in range(ROW_CH):                 # fill bottom row
        mem[(N_ROWS - 1) * SCR_STRIDE + c] = FILL

# Walk region: rows 0..8 + 11..24 (rows 9..10 = offsets 360..439 excluded —
# MEASURED marker-glyph zone; 24 B margin each side).
walk = list(range(0, 9 * SCR_STRIDE)) + list(range(11 * SCR_STRIDE, PAGE_B))
assert len(walk) == 920, "walk region size"

# Sensitivity asserts (§10): the scrolled state must differ from the
# unscrolled pattern (a no-op scroll would change the sum -> guest mismatch
# vs oracle would be caught; and an empty/degenerate page is rejected).
pat = bytearray(PAGE_B)
for i in range(PAGE_B):
    pat[i] = (0x41 + i % 26) & 0xFF
s_pat = sum(pat[i] for i in walk) & 0xFFFF
s_scr = sum(mem[i] for i in walk) & 0xFFFF
assert s_pat != s_scr, "scroll did not change the walked region — degenerate"
assert TOTAL < N_ROWS, "TOTAL >= N_ROWS would fill every walked row — insensitive"

s = 0
for i in walk:
    s = (s + mem[i]) & 0xFFFF

print(f"WB_CKS_EXPECT={s:04X}")
