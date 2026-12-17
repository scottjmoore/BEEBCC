#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/sort/sort.c.

Reproduces the guest EXACTLY (brief requirement): same seed, same LCG
constants, same uint16 masking, same sort loop structure (restructured
while + break so the counts mirror exactly).

Explicit target-width semantics (PLAN §9 / bench/README.md §2):
  - LCG: x = (x * 3141 + 1597) & 0xFFFF per step (uint16 wrap — explicit)
  - cmp: value comparisons performed (each shift-loop iteration, INCLUDING
    the final failing one; the j==0 loop exit performs NO value comparison —
    mirrored exactly)
  - swp: element shifts performed
Pure integer arithmetic — no floats, no host-dependent values, no timestamps.

Run:  python3 bench/workloads/sort/expected-gen.py
Emits WB_CKS_EXPECT (hex8 = cmp hex4 + swp hex4), WB_CMP, WB_SWP, WB_RESULTS.
Determinism: re-running gives identical output.
"""

N = 64          # WB_N — MUST match meta (WB_DEFS -DWB_N=64)
SEED = 0x1234   # LCG_SEED — MUST match the guest source
A = 3141        # LCG_A
C = 1597        # LCG_C

# LCG fill (mirrors fill_arr() exactly, uint16 wrap per step)
x = SEED
arr = []
for _ in range(N):
    x = (x * A + C) & 0xFFFF
    arr.append(x)

# Insertion sort with EXACT count mirroring of the guest loop
cmp = 0
swp = 0
for i in range(1, N):
    key = arr[i]
    j = i
    while j > 0:
        cmp += 1                       # value comparison performed
        if arr[j - 1] > key:
            arr[j] = arr[j - 1]        # shift
            j -= 1
            swp += 1
        else:
            break                      # j==0 exit carries NO cmp
    arr[j] = key

# Self-check: result must be sorted (non-decreasing) — a broken sort fails.
assert all(arr[k] <= arr[k + 1] for k in range(N - 1)), "result not sorted"

# Count bounds (hex4 representable): worst-case cmp/swp for N=64 is 2016.
assert 0 <= cmp <= 0xFFFF and 0 <= swp <= 0xFFFF

print("WB_CKS_EXPECT=%04X%04X" % (cmp, swp))   # hex8 two-field token
print("WB_CMP=%d" % cmp)
print("WB_SWP=%d" % swp)
print("WB_RESULTS=%d" % N)
print("WB_N=%d" % N)
