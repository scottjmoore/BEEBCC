#!/usr/bin/env python3
"""BeebCC M1 raw-capture stream verifier (PLAN.md §5 step 5).

Byte-exact assertions with explicit occurrence counts on beebjit
-terminal raw stdout captures. Written for M1 because streamcheck.py's
raw mode additionally demands the literal-backslash form for lines
containing \\r/\\n escapes, so a newline-terminated assertion can never
pass there (quirk reported to the director; streamcheck.py untouched).

SEQ syntax:
  - escapes interpreted: \\r \\n \\t \\\\ and \\xHH (hex byte)
  - optional ":N" suffix = expected occurrence count (default 1);
    ":0" asserts the sequence must NOT occur (negative control)

Usage:
  m1check.py CAPTURE FILE SEQ[:N] [SEQ[:N] ...]

Verdict: PASS if every SEQ occurs exactly N times; FAIL otherwise.
Exit code 0 = PASS, 1 = FAIL. Occurrence offsets are printed for the
run record (ordering across SEQs is inspected in the summary, not
enforced, because boot banner precedes program output by design).
"""

import re
import sys


def decode(seq: str) -> bytes:
    """Interpret \\r \\n \\t \\\\ and \\xHH escapes."""
    out = bytearray()
    i = 0
    while i < len(seq):
        c = seq[i]
        if c == "\\" and i + 1 < len(seq):
            n = seq[i + 1]
            if n == "r":
                out.append(0x0D); i += 2; continue
            if n == "n":
                out.append(0x0A); i += 2; continue
            if n == "t":
                out.append(0x09); i += 2; continue
            if n == "\\":
                out.append(0x5C); i += 2; continue
            if n == "x" and i + 3 < len(seq):
                out.append(int(seq[i + 2:i + 4], 16)); i += 4; continue
            out.append(ord(c)); i += 1; continue
        out.append(ord(c))
        i += 1
    return bytes(out)


def count_occurrences(data: bytes, target: bytes) -> list:
    """All occurrence offsets (non-overlapping scan; targets here never
    self-overlap in a meaningful way for capture assertions)."""
    offs = []
    start = 0
    while True:
        p = data.find(target, start)
        if p < 0:
            return offs
        offs.append(p)
        start = p + 1  # allow overlap detection; counts stay honest
    return offs


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    cap = sys.argv[1]
    data = open(cap, "rb").read()
    print(f"capture: {cap} ({len(data)} bytes)")

    all_ok = True
    for spec in sys.argv[2:]:
        if ":" in spec:
            seq_s, n_s = spec.rsplit(":", 1)
            try:
                n = int(n_s)
            except ValueError:
                print(f"FAIL: bad count in spec {spec!r}")
                all_ok = False
                continue
        else:
            seq_s, n = spec, 1
        target = decode(seq_s)
        offs = count_occurrences(data, target)
        ok = len(offs) == n
        all_ok = all_ok and ok
        where = ", ".join(str(o) for o in offs) if offs else "-"
        print(f"{'OK  ' if ok else 'FAIL'}: {seq_s!r} expected {n}, found {len(offs)} @ [{where}]")

    print(f"VERDICT: {'PASS' if all_ok else 'FAIL'}")
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())