#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/div/div.c.

Explicit target-width semantics (PLAN §9): uint16 dividend/quotient/
remainder, uint8-range divisor (b = i+1, 1..ITER — never zero); wrapping
uint16 accumulation (& 0xFFFF). Pure integer arithmetic; deterministic.

Run:  python3 bench/workloads/div/expected-gen.py
"""

ITER = 200  # WB_ITER — MUST match meta

acc = 0
for i in range(ITER):
    a = (i * 37 + 11) & 0xFFFF   # uint16 dividend pattern
    b = i + 1                    # divisor 1..ITER (never 0)
    q = a // b                   # uint16 quotient (a <= 0xFFFF, b >= 1)
    r = a % b
    acc = (acc + q + r) & 0xFFFF

print("WB_CKS_EXPECT=%04X" % acc)
print("WB_RESULTS=%d" % ITER)    # divides performed
print("WB_ITER=%d" % ITER)