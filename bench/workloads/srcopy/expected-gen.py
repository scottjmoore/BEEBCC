#!/usr/bin/env python3
"""srcopy oracle — expected checksum for bench/workloads/srcopy.

Pattern definition (MIRRORED by srcopy.c pat(); changes require regenerating
both sides — this script is the single source of truth):
    pat(i) = (0x2B + 17*i + 5*(i >> 8)) & 0xFF    (i = 0..WB_N-1)

Checksum (brief: "fixed pattern, checksum = sum"): wrapping uint16 sum of
the sideways dst region read back after the copy (WB_N = 4096 default).
Computed OFF-TARGET — the guest emits its OBSERVED sum from the read-back
buffer; this script is the independent expectation path (demo.c precedent).

Run:  python3 bench/workloads/srcopy/expected-gen.py [N]   (default 4096)
Emits: SRCOPY-CK=<hex4>
"""
import sys

def pat(i):
    return (0x2B + 17 * i + 5 * (i >> 8)) & 0xFF

def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 4096
    s = 0
    for i in range(n):
        s = (s + pat(i)) & 0xFFFF
    print("SRCOPY-CK=%04X" % s)
    print("# N=%d raw_sum=%d" % (n, sum(pat(i) for i in range(n))))

if __name__ == "__main__":
    main()