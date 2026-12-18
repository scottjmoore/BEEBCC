#!/usr/bin/env python3
"""dfsread oracle + fixture generator — bench/workloads/dfsread.

Fixture: 16 blocks x 256 B = 4096 B, deterministic pattern (mirrored in
the notes/meta; the guest NEVER recomputes the expectation — expected-gen
is the independent code path, demo.c precedent):
    pat(i) = (0x5C + 13*i + 7*(i >> 8)) & 0xFF      (i = 0..4095)
Checksum: wrapping uint16 sum of the loaded buffer.

Run:
  python3 bench/workloads/dfsread/expected-gen.py           -> CK + block sums
  python3 bench/workloads/dfsread/expected-gen.py --write  -> also writes data.bin
Determinism: no timestamps, no host-dependent values.
"""
import sys

NB, BSZ = 16, 256
N = NB * BSZ

def pat(i):
    return (0x5C + 13 * i + 7 * (i >> 8)) & 0xFF

def main():
    data = bytes(pat(i) for i in range(N))
    s = 0
    for i in range(N):
        s = (s + data[i]) & 0xFFFF
    print("DFSREAD-CK=%04X" % s)
    print("# raw_sum=%d  N=%d (%d blocks x %d B)" % (sum(data), N, NB, BSZ))
    print("# per-block wrapped sums:")
    for b in range(NB):
        bs = 0
        for j in range(BSZ):
            bs = (bs + data[b * BSZ + j]) & 0xFFFF
        print("#   block %2d: %04X" % (b, bs))
    if "--write" in sys.argv:
        import os
        out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data.bin")
        with open(out, "wb") as f:
            f.write(data)
        print("# wrote %s (%d bytes)" % (out, len(data)))

if __name__ == "__main__":
    main()