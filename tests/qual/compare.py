#!/usr/bin/env python3
"""BeebCC M9.1 — frame comparator with PRE-DECLARED diagnostics (§3.1).

The expected frame comes from tests/qual/oracle.py (independent, outside
the program under test). The observed frame comes from the CPU adapter.
This comparator never modifies golden data — negative controls hand it
disposable corrupted copies (tests/qual/README.md "negative controls").

Usage:
  compare.py --expected FRAME_ASCII --observed-hex HEXBYTES

Pre-declared diagnostics (stdout; one line):
  QUAL-DIAG: MATCH
  QUAL-DIAG: OBSERVED-LENGTH:<n> expected 14
  QUAL-DIAG: EXPECTED-SIDE-LENGTH:<n> expected 14
  QUAL-DIAG: EXPECTED-MISMATCH@<off>: expected <ee> observed <oo>

Both sides must be exactly FRAME_LEN bytes; there is no zip-style
leniency for extra or missing expected bytes. Exit codes: 0 = MATCH,
1 = mismatch (diagnostic printed).
"""

import argparse
import sys

FRAME_LEN = 14  # 'Q' + 3 × 4 hex digits + '!' — Appendix A frame


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--expected", required=True)
    ap.add_argument("--observed-hex", required=True)
    args = ap.parse_args(argv)

    try:
        obs = bytes.fromhex(args.observed_hex)
    except ValueError:
        print("QUAL-DIAG: OBSERVED-LENGTH:invalid-hex expected %d"
              % FRAME_LEN)
        return 1

    exp = args.expected.encode("ascii", "replace")
    if len(obs) != FRAME_LEN:
        print("QUAL-DIAG: OBSERVED-LENGTH:%d expected %d"
              % (len(obs), FRAME_LEN))
        return 1
    if len(exp) != FRAME_LEN:
        print("QUAL-DIAG: EXPECTED-SIDE-LENGTH:%d expected %d"
              % (len(exp), FRAME_LEN))
        return 1
    for i in range(FRAME_LEN):
        e = exp[i]
        o = obs[i]
        if e != o:
            print("QUAL-DIAG: EXPECTED-MISMATCH@%d: expected %02x "
                  "observed %02x" % (i, e, o))
            return 1
    print("QUAL-DIAG: MATCH")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))