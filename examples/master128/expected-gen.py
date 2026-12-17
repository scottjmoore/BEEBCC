#!/usr/bin/env python3
"""M5-5 demo fixture generator — expected checksums for examples/master128/demo.c.

The demo's asset blocks are the EXPLICIT pattern pat(i, j) below (block i,
byte j, j in 0..1663; NBLK=20, BLKSZ=1664 -> 33,280 B > 32 KiB; last byte =
block-index trailer so the wrapped sums are per-block distinct).
The guest compares each read-back block's 16-bit wrapped sum against the
EXPECTED table below — this script generates that table OFF-TARGET (the
expectation is computed by an independent code path from the same explicit
pattern definition; the guest never recomputes it).

Run:  python3 examples/master128/expected-gen.py
Emits the C literal table (paste into demo.c between the EXPECTED markers).
Determinism: no timestamps, no host-dependent values.
"""

NBLK, BLKSZ = 20, 1664

def pat(i, j):
    # Trailer design (demo.c pat()): last byte = block index -> the wrapped
    # sum varies per block (distinct). Early linear/XOR-only variants gave
    # every block the SAME sum (uniform residue coverage) — superseded.
    if j == BLKSZ - 1:
        return i
    return (0x5C + 13 * i + 7 * j) & 0xFF

def checksum(i):
    s = 0
    for j in range(BLKSZ):
        s = (s + pat(i, j)) & 0xFFFF
    return s

def main():
    vals = [checksum(i) for i in range(NBLK)]
    print("static const uint16_t EXPECTED[NBLK] = {")
    for r in range(0, NBLK, 8):
        row = vals[r:r + 8]
        print("    " + ", ".join("0x%04X" % v for v in row) +
              ("," if r + 8 < NBLK else ""))
    print("};")
    # sanity: the pattern must be block-distinct (cross-block confusion fails)
    assert len({tuple(pat(i, j) for j in range(64)) for i in range(NBLK)}) == NBLK
    total = NBLK * BLKSZ
    assert total > 32 * 1024, total
    print("/* %d blocks x %d B = %d B (> 32 KiB); pattern block-distinct */"
          % (NBLK, BLKSZ, total))

if __name__ == "__main__":
    main()