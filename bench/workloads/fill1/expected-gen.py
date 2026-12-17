#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/fillX/fill.c.

Explicit target-width semantics (PLAN §9 / bench/README.md §2):
  - dst: uint8_t buffer, filled with the constant FILLVAL=0xA5 over
    dst[OFF .. OFF+BSZ-1] (uniform memset-style fill)
  - sum: uint16_t wrapping (& 0xFFFF after every accumulation — mirrors the
    guest's explicit uint16_t casts; no host-width promotion)
Pure integer arithmetic — no floats, no host-dependent values, no timestamps.

Run:  python3 bench/workloads/fillX/expected-gen.py [OFF]
Default OFF=1 (this directory's variant). Emits WB_CKS_EXPECT (hex4).
NOTE: for a uniform fill the expected sum is variant-INDEPENDENT by
construction ((BSZ * FILLVAL) & 0xFFFF for every OFF) — recorded honestly;
the per-variant differentiation in this workload is the MEASURED CYCLES,
not the checksum.
Determinism: re-running gives identical output.
"""

import sys

BSZ = 8192          # WB_BSZ — MUST match meta (WB_DEFS -DWB_BSZ=8192)
OFF = int(sys.argv[1]) if len(sys.argv) > 1 else 1   # WB_OFF
FILLVAL = 0xA5      # must match the guest's FILLVAL

s = 0
for _ in range(BSZ):
    s = (s + FILLVAL) & 0xFFFF          # uint16_t wrapping add

# Closed-form cross-check: BSZ * FILLVAL mod 65536.
assert s == (BSZ * FILLVAL) & 0xFFFF, (s, (BSZ * FILLVAL) & 0xFFFF)

print("WB_CKS_EXPECT=%04X" % s)
print("WB_OFF=%d" % OFF)
print("WB_BSZ=%d" % BSZ)
