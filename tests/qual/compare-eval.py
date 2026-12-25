#!/usr/bin/env python3
"""BeebCC M9.2 — corpus frame comparator with PRE-DECLARED diagnostics.

Same discipline as tests/qual/compare.py (M9.1) but for the variable-width
M9.2 frame: 'E' + per-case hex (width = result-type width, from the
frozen corpus) + '!'. Expected frame comes from evaluator.py --frame
(independent of the program under test); observed frame from the CPU
adapter. Golden data is never modified — negative controls hand this
comparator disposable corrupted copies.

Usage:
  compare-eval.py --expected FRAME_ASCII --observed-hex HEXBYTES
                 --expected-len N   (canonical frame length from the
                                     evaluator — golden, never from the
                                     possibly-corrupted expected copy)

Pre-declared diagnostics (stdout; one line):
  EVAL-DIAG: MATCH
  EVAL-DIAG: OBSERVED-LENGTH:<n> expected <N>
  EVAL-DIAG: EXPECTED-SIDE-LENGTH:<n> expected <N>
  EVAL-DIAG: EXPECTED-MISMATCH@<off>: expected <ee> observed <oo>

Both sides must be exactly N bytes; no zip-style leniency for extra or
missing bytes. Expected-side length is checked against the CANONICAL N
(M9.1 QA D-MED discipline: expected bytes are as load-bearing as observed
bytes — a corrupted expected copy cannot redefine the comparison width).
Exit codes: 0 MATCH, 1 mismatch (diagnostic printed), 2 usage/parse problem.
"""

import argparse
import sys


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--expected", required=True)
    ap.add_argument("--observed-hex", required=True)
    ap.add_argument("--expected-len", type=int, required=True,
                    help="canonical frame length (evaluator golden)")
    args = ap.parse_args(argv)

    n = args.expected_len
    if n <= 0:
        print("EVAL-DIAG: EXPECTED-SIDE-LENGTH:invalid expected >0")
        return 2

    try:
        obs = bytes.fromhex(args.observed_hex)
    except ValueError:
        print("EVAL-DIAG: OBSERVED-LENGTH:invalid-hex expected %d" % n)
        return 1

    exp = args.expected.encode("ascii", "replace")
    if len(obs) != n:
        print("EVAL-DIAG: OBSERVED-LENGTH:%d expected %d" % (len(obs), n))
        return 1
    if len(exp) != n:
        print("EVAL-DIAG: EXPECTED-SIDE-LENGTH:%d expected %d"
              % (len(exp), n))
        return 1
    for i in range(n):
        if exp[i] != obs[i]:
            print("EVAL-DIAG: EXPECTED-MISMATCH@%d: expected %02x observed %02x"
                  % (i, exp[i], obs[i]))
            return 1
    print("EVAL-DIAG: MATCH")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))