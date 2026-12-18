#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/mandel7/mandel7.c.

Mirrors the guest loop EXACTLY (escape check BEFORE the update, break at
the escaping iteration, ramp index (it*10)/MAXIT, per-row explicit CRLF,
incremental c_re/c_im — same order as the guest for-loop). Explicit
target-width semantics (PLAN §9), all bounds ASSERTED here:
  - coords c_re/c_im/zr/zi: int16_t 8.8 fixed point (value V represents
    V/256); Python int -> range-checked against [-2^15, 2^15)
  - intermediates ar/ai/cross: int32_t (llvm-mos `long` = 32-bit); host
    cross-validation build uses 64-bit long — identical VALUES at these
    parameters (bounds asserted below prove no overflow in either width)
  - signed >> is ARITHMETIC: Python >> floors, identical to llvm's asr
  - checksum: wrapping uint16 sum of the 900 rendered chars (<= 900*'@'
    = 57,600 < 65,536 — no wrap at these parameters, masked anyway for
    explicitness; per-step cast keeps retargeted windows wrap-consistent)
Fixed-point arithmetic only — NO floats, no host-dependent values.

Constants MUST match meta WB_DEFS (single source of truth: the runner
passes the same -D tokens to the guest build; native-check uses the same).

Run:  python3 bench/workloads/mandel7/expected-gen.py [--dump]
  --dump additionally prints the rendered 30x30 char grid (visual check).
"""
import sys

WB_W = 30        # WB_DEFS -DWB_W=30
WB_H = 30        # WB_DEFS -DWB_H=30
WB_MAXIT = 30    # WB_DEFS -DWB_MAXIT=30
WB_S = 256       # WB_DEFS -DWB_S=256
WB_X0 = -672     # WB_DEFS -DWB_X0=-672
WB_DX = 32       # WB_DEFS -DWB_DX=32
WB_Y0 = -450     # WB_DEFS -DWB_Y0=-450
WB_DY = 30       # WB_DEFS -DWB_DY=30
ESC = 4 * WB_S * WB_S          # 262144 (guest: (4L * S * S))
RAMP = "@%#*+=-:. "            # 10 density levels, INVERTED (guest ramp[])

def u16(v):
    return v & 0xFFFF

def s16(v, what):
    assert -2**15 <= v < 2**15, "int16 overflow: %s = %d" % (what, v)
    return v

def s32(v, what):
    assert -2**31 <= v < 2**31, "int32 overflow: %s = %d" % (what, v)
    return v

total_iters = 0
ck = 0
grid = []
for row in range(WB_H):
    c_im = s16(WB_Y0 + row * WB_DY, "c_im")     # -450 .. +420
    c_re = WB_X0                                # invariant across cols
    line = []
    for col in range(WB_W):
        zr = 0
        zi = 0
        it = 0
        while it < WB_MAXIT:
            ar = s32(zr * zr, "ar")             # int32 intermediate
            ai = s32(zi * zi, "ai")
            assert -2**31 <= ar + ai < 2**31, "int32 overflow: ar+ai"
            if ar + ai > ESC:                   # escaped — BREAK before update
                break
            cross = s32((zr * zi) << 1, "cross")
            # arithmetic shift (Python >> floors == llvm asr for negatives)
            zr = s16(((ar - ai) >> 8) + c_re, "zr post-update")
            zi = s16(((cross >> 8) + c_im), "zi post-update")
            it += 1
        total_iters += it
        ch = ord(' ') if it >= WB_MAXIT else ord(RAMP[(it * 10) // WB_MAXIT])
        ck = u16(ck + ch)                       # uint16 wrap, per-step cast
        line.append(chr(ch))
        c_re = s16(c_re + WB_DX, "c_re")        # -672 .. +256
    grid.append("".join(line))

print("WB_CKS_EXPECT=%04X" % ck)
print("WB_RESULTS=%d" % (WB_W * WB_H))          # rendered chars
print("WB_TOTAL_ITERS=%d" % total_iters)
print("WB_WINDOW=%dx%d" % (WB_W, WB_H))

if "--dump" in sys.argv:
    print("# rendered set (MODE 4 30x30, inverted ramp):")
    for line in grid:
        print("|" + line + "|")