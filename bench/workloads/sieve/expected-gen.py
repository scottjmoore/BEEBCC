#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/sieve/sieve.c.

Explicit target-width semantics (PLAN §9 / bench/README.md §2):
  - flags: uint8_t array (0 = prime candidate, 1 = composite)
  - sum:   uint16_t wrapping add (& 0xFFFF after every accumulation —
    identical to the guest's explicit uint16_t semantics; no host-width
    promotion assumption in either direction)
  - p*p guarded by p < 256 exactly as the guest guards it (no uint16 wrap)
Pure integer arithmetic — no floats, no host-dependent values, no timestamps.

Run:  python3 bench/workloads/sieve/expected-gen.py
Emits WB_CKS_EXPECT (hex4, for meta) and WB_RESULTS (cycles-per-result
denominator). Determinism: re-running gives identical output.
"""

N = 2048  # WB_N — MUST match meta (WB_DEFS -DWB_N=2048)

flags = [0] * N  # uint8 semantics: values stay 0/1
primes = 0
s = 0            # uint16 accumulator
for p in range(2, N):
    if flags[p]:
        continue
    primes += 1
    s = (s + p) & 0xFFFF          # uint16_t wrapping add
    if p < 256:                   # guest guard: p*p cannot wrap uint16
        sq = p * p                # <= 65025, fits uint16
        if sq < N:
            for m in range(sq, N, p):
                flags[m] = 1      # uint8 store

# Cross-check against a known-count identity for the fixture size:
# pi(2048) = number of primes < 2048. Independent trial-division recount:
def is_prime(n):
    if n < 2:
        return False
    i = 2
    while i * i <= n:
        if n % i == 0:
            return False
        i += 1
    return True

pi = sum(1 for n in range(2, N) if is_prime(n))
assert pi == primes, (pi, primes)

print("WB_CKS_EXPECT=%04X" % s)
print("WB_RESULTS=%d" % primes)   # primes in [2, N-1]
print("WB_N=%d" % N)