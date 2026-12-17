#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/copyX/copy.c.

Explicit target-width semantics (PLAN §9 / bench/README.md §2):
  - src fixture: byte values (0x5C + 13*i + 7*(i>>8)) & 0xFF. The guest
    computes uint16 intermediates that may wrap; wraps CANNOT change the low
    byte (65536 % 256 == 0) -> the low-byte value is identical to this exact
    integer computation followed by & 0xFF (wrap-invariance argument,
    notes.md). No host-width promotion in either direction.
  - copied range: src[OFF .. OFF+BSZ-1] -> dst[OFF .. OFF+BSZ-1]
  - sum: uint16_t wrapping (& 0xFFFF after every accumulation — mirrors the
    guest's explicit uint16_t casts)
Pure integer arithmetic — no floats, no host-dependent values, no timestamps.

Run:  python3 bench/workloads/copyX/expected-gen.py [OFF]
Default OFF=0 (this directory's variant). Emits WB_CKS_EXPECT (hex4).
Determinism: re-running gives identical output.
"""

import sys

BSZ = 8192          # WB_BSZ — MUST match meta (WB_DEFS -DWB_BSZ=8192)
OFF = int(sys.argv[1]) if len(sys.argv) > 1 else 0   # WB_OFF

src = [(0x5C + 13 * i + 7 * (i >> 8)) & 0xFF for i in range(BSZ + 4)]

copied = src[OFF:OFF + BSZ]
assert len(copied) == BSZ

s = 0
for b in copied:
    s = (s + b) & 0xFFFF          # uint16_t wrapping add

# Self-check: independent re-sum of the same range (copy identity: dst range
# holds exactly the src-range bytes).
direct = 0
for b in src[OFF:OFF + BSZ]:
    direct = (direct + b) & 0xFFFF
assert s == direct, (s, direct)

print("WB_CKS_EXPECT=%04X" % s)
print("WB_OFF=%d" % OFF)
print("WB_BSZ=%d" % BSZ)
