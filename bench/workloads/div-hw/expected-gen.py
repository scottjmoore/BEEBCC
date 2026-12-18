#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/div-hw/div-hw.c.

Mirrors the guest loop EXACTLY (PLAN §9 widths): uint16 dividend pattern
a = 37*i + 11 (wrapping), divisor b = i+1 (1..ITER, never 0 — at ITER=20000
b exceeds 255 for i >= 255; the 16-bit-divisor path is recorded, deterministic),
q = a/b, r = a%b, wrapping uint16 accumulation (& 0xFFFF). Pure integer
arithmetic; deterministic.

Run:  python3 bench/workloads/div-hw/expected-gen.py
"""

ITER = 20000  # WB_ITER — MUST match meta (div x100, D9 scaled)

acc = 0
for i in range(ITER):
    a = (i * 37 + 11) & 0xFFFF   # uint16 dividend pattern (wrapping)
    b = i + 1                    # divisor 1..ITER (never 0; uint16 range)
    q = a // b                   # uint16 quotient
    r = a % b
    acc = (acc + q + r) & 0xFFFF

print("WB_CKS_EXPECT=%04X" % acc)
print("WB_RESULTS=%d" % ITER)    # divides performed
print("WB_ITER=%d" % ITER)