#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/mul/mul.c.

Explicit target-width semantics (PLAN §9): uint16_t wrapping — every
operand and the product masked & 0xFFFF exactly as the guest's explicit
uint16_t casts; no host-width promotion assumptions. Pure integer
arithmetic; deterministic; no timestamps.

Run:  python3 bench/workloads/mul/expected-gen.py
"""

ITER = 256  # WB_ITER — MUST match meta

acc = 0
for i in range(ITER):
    a = (i * 7 + 3) & 0xFFFF      # uint16 operand pattern
    b = (i * 13 + 5) & 0xFFFF
    p = (a * b) & 0xFFFF          # uint16 multiply result (low 16 bits)
    acc = (acc + p) & 0xFFFF

print("WB_CKS_EXPECT=%04X" % acc)
print("WB_RESULTS=%d" % ITER)     # multiplies performed
print("WB_ITER=%d" % ITER)