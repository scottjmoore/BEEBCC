#!/usr/bin/env python3
"""BeebCC M9.1 — independent target-width oracle (Appendix A table).

CONTRACT
========
This oracle is INDEPENDENT of the program under test: the expected stream
is derived here, by hand, from the BeebCC target data model (PLAN.md §7 /
SPEC: 8-bit unsigned plain char, 16-bit short AND int, 32-bit long, 64-bit
long long, 16-bit pointers, little endian). It never compiles or executes
widths.c — no expected value may originate inside the code under test.

The three cases and their hand derivations (BEEBCC-Development-Plan.md
Appendix A table, re-derived independently for this file):

  case wrap-u16   (uint16_t)(a + b),  a = 60000u, b = 10000u (uint16_t)
      Promotions: both operands rank int (16-bit). int cannot represent
      every uint16_t value, so the ususal-arithmetic-conversion result
      type is uint16_t; the addition is evaluated at 16 bits:
          60000 + 10000 = 70000;  70000 mod 65536 = 4464 = 0x1170.
      Expected hex digits: 1170

  case cmp-mixed  (uint16_t)(neg < one),  neg = -1 (int16_t), one = 1u
      Both operands rank int16_t/uint16_t — SAME rank (16-bit). One
      operand unsigned -> the usual arithmetic conversions convert the
      signed operand to unsigned: -1 -> 65535 (mod 2^16). Comparison:
          65535 < 1  ->  false  ->  int 0  ->  (uint16_t) 0 = 0x0000.
      Expected hex digits: 0000

  case promote-u8 (uint16_t)(byte + 1),  byte = 255u (uint8_t)
      Integer promotion: uint8_t promotes to int (16-bit int represents
      EVERY uint8_t value), so 255 + 1 is computed as int = 256 (no wrap:
      256 is representable). Destination conversion uint16_t keeps 256:
          256 = 0x0100.
      Expected hex digits: 0100

Frame assembly (fixture order, no trailing newline):
      'Q' + 1170 + 0000 + 0100 + '!'  =  "Q117000000100!"  (14 ASCII bytes)

USAGE
  oracle.py --version          oracle schema version
  oracle.py --frame            expected frame (raw ASCII)
  oracle.py --case NAME        expected 4 hex digits for one case
  oracle.py --json             all expectations as one JSON object
"""

import json
import sys

ORACLE_VERSION = "1"

CASES = [
    # (name, expected hex digits, derivation one-liner)
    ("wrap-u16", "1170",
     "60000+10000=70000; 70000 mod 65536 = 4464 = 0x1170 (16-bit unsigned)"),
    ("cmp-mixed", "0000",
     "same rank, one unsigned: -1 -> 65535; 65535 < 1 false -> 0 = 0x0000"),
    ("promote-u8", "0100",
     "uint8_t 255 promotes to int; 255+1 = 256; (uint16_t)256 = 0x0100"),
]

FRAME_PREFIX = "Q"
FRAME_SUFFIX = "!"
FRAME_LEN = 14  # 1 + 4 + 4 + 4 + 1


def expected_frame():
    return FRAME_PREFIX + "".join(c[1] for c in CASES) + FRAME_SUFFIX


def main(argv):
    if not argv or argv[0] == "--version":
        print(ORACLE_VERSION)
        return 0
    if argv[0] == "--frame":
        print(expected_frame(), end="")
        print()
        return 0
    if argv[0] == "--case":
        if len(argv) < 2:
            print("oracle: --case needs NAME", file=sys.stderr)
            return 2
        for name, hexd, _ in CASES:
            if name == argv[1]:
                print(hexd)
                return 0
        print("oracle: unknown case %s (have: %s)"
              % (argv[1], ", ".join(c[0] for c in CASES)), file=sys.stderr)
        return 2
    if argv[0] == "--json":
        print(json.dumps({
            "oracle_version": ORACLE_VERSION,
            "frame": expected_frame(),
            "frame_len": FRAME_LEN,
            "cases": [{"name": n, "expected_hex": h, "derivation": d}
                      for n, h, d in CASES],
        }))
        return 0
    print("oracle: unknown mode %s (--version|--frame|--case NAME|--json)"
          % argv[0], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))