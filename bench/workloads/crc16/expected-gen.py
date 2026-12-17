#!/usr/bin/env python3
"""Off-target expected-checksum generator — bench/workloads/crc16/crc16.c.

CRC-16/CCITT-FALSE: poly 0x1021 (MSB-first), init 0xFFFF, no reflection,
no final XOR. Buffer pattern is the EXPLICIT formula from crc16.c's fill()
(the guest never recomputes the expectation — this script is the independent
code path, examples/master128/expected-gen.py pattern).

Explicit target-width semantics (PLAN §9): uint16_t masking after every
operation (no host-width promotion assumptions); uint8_t buffer values.
Pure integer arithmetic — no floats, no host-dependent values.

Run:  python3 bench/workloads/crc16/expected-gen.py
"""

N = 1024  # WB_N — MUST match meta (WB_DEFS -DWB_N=1024)

def bufbyte(i):
    # guest: buf[i] = (uint8_t)((0x5C + 13*i + 7*(i >> 8)) & 0xFF), i uint16
    return (0x5C + 13 * i + 7 * (i >> 8)) & 0xFF

crc = 0xFFFF  # uint16 init
for i in range(N):
    crc = (crc ^ (bufbyte(i) << 8)) & 0xFFFF        # uint16 xor/shift
    for _ in range(8):
        if crc & 0x8000:
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF
        else:
            crc = (crc << 1) & 0xFFFF

# Known-answer self-check (CRC-16/CCITT-FALSE of "123456789" = 0x29B1):
def crc_of(s):
    c = 0xFFFF
    for ch in s.encode():
        c = (c ^ (ch << 8)) & 0xFFFF
        for _ in range(8):
            c = ((c << 1) ^ 0x1021) & 0xFFFF if (c & 0x8000) else (c << 1) & 0xFFFF
    return c

assert crc_of("123456789") == 0x29B1, "algorithm self-check failed"

print("WB_CKS_EXPECT=%04X" % crc)
print("WB_RESULTS=%d" % N)   # bytes processed
print("WB_N=%d" % N)