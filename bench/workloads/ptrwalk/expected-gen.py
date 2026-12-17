#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/ptrwalk/ptrwalk.c.

Explicit target-width semantics (PLAN §9 / bench/README.md §2):
  - vals: uint16 (i * 37 + 11) — no wrap for i <= 255 (max 9446)
  - chain: cyclic STEP-step order, (c + STEP) & (N-1); STEP=7 coprime with
    N=256 -> single full cycle (asserted via math.gcd)
  - sum: uint16_t wrapping (& 0xFFFF after every accumulation — mirrors the
    guest's explicit uint16_t casts; no host-width promotion)
Pure integer arithmetic — no floats, no host-dependent values, no timestamps.

Run:  python3 bench/workloads/ptrwalk/expected-gen.py
Emits WB_CKS_EXPECT (hex4), WB_RESULTS (nodes/hops). Determinism: re-running
gives identical output.
"""

import math

N = 256      # WB_NODES — MUST match meta (WB_DEFS -DWB_NODES=256)
STEP = 7     # WB_STEP  — MUST match meta (WB_DEFS -DWB_STEP=7)

assert math.gcd(STEP, N) == 1, "STEP must be coprime with N for a full cycle"

vals = [(i * 37 + 11) & 0xFFFF for i in range(N)]   # uint16, no wrap here

nxt = [0] * N
c = 0
for _ in range(N):
    nx = (c + STEP) & (N - 1)
    nxt[c] = nx
    c = nx
assert c == 0, "chain must be cyclic back to the head"

# Walk from the head; terminate on head revisit (mirrors the guest do-while).
p = 0
s = 0                      # uint16 accumulator
visited = []
while True:
    s = (s + vals[p]) & 0xFFFF
    visited.append(p)
    p = nxt[p]
    if p == 0:
        break

# Self-checks: full cycle — every node visited exactly once; walk sum equals
# the independent direct sum of all values (uint16 addition is order-free mod
# 2^16, so a correct full-cycle walk is sum-invariant under visit order).
assert len(visited) == N, len(visited)
assert len(set(visited)) == N, "node visited more than once"
direct = 0
for v in vals:
    direct = (direct + v) & 0xFFFF
assert s == direct, (s, direct)

print("WB_CKS_EXPECT=%04X" % s)
print("WB_RESULTS=%d" % N)      # nodes = hops (1 hop per node)
print("WB_NODES=%d" % N)
print("WB_STEP=%d" % STEP)
