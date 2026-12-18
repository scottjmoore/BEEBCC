#!/usr/bin/env python3
"""mosout oracle — expected checksum for bench/workloads/mosout.

Pattern definition (MIRRORED by mosout.c pat(); any change to one side
requires regenerating the other — single source of truth here):
    pat(i) = 33 + ((i + (i >> 6)) & 0x3F)   # printable ASCII 33..96
    Width-explicit: shift/add/AND only — identical at EVERY integer
    width (no multiply/divide; M6-4a 16-bit-wrap lesson, notes.md).

Checksum (brief: "fixed byte pattern; checksum = sum"): wrapping uint16 sum
of pat(i) over i in 0..WB_N-1. Computed OFF-TARGET — the guest never
recomputes the expectation (independent code path, demo.c/expected-gen.py
precedent).

Run:  python3 bench/workloads/mosout/expected-gen.py [N]   (default 4096)
Emits: MOSOUT-CK=<hex4>
"""
import sys

def pat(i):
    return 33 + ((i + (i >> 6)) & 0x3F)

def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 4096
    s = 0
    for i in range(n):
        s = (s + pat(i)) & 0xFFFF
    print("MOSOUT-CK=%04X" % s)
    print("# N=%d raw_sum=%d" % (n, sum(pat(i) for i in range(n))))

if __name__ == "__main__":
    main()