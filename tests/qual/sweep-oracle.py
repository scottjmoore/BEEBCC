#!/usr/bin/env python3
"""BeebCC M9.3a-ii — sweep aggregator (STANDALONE, INDEPENDENT).

Plan §5 M9.3: "Cross-check the aggregator with an independent
implementation." This module imports NOTHING from the qual suite (no
evaluator, no gen_corpus) — the fixture C files are the implementation
under test; this oracle re-derives every expected value with its own
arithmetic. --self-test carries the FNV-1a known-answer plus detector
controls (nibble flip, compensating tuple swap, duplication,
truncation, malformed hex) proving the comparator catches swapped
positions / compensating errors (plan requirement).

M9 CORRECTIVE F01 (2026-12-26, v1.0.27): the pairs sweep previously
agreed on a LOSSY shift-1 checksum spec (224-position dead window per
row: y_i * 2^(255-i) == 0 mod 2^32 for i <= 223) which this oracle
MIRRORED — the "independent" side was not independent in effect. That
spec is REMOVED here and in fixtures/sweep-pairs.c. Pairs verification
is now EXACT TUPLE-BY-TUPLE: every one of the 65,536 results per op is
emitted (4 hex) and compared individually; EVERY result contributes to
verification by construction.

Expected values (pairs) derive from the C/TARGET semantics declared in
the plan boundary — NOT from the fixture's (removed) hash spec:
  + -> uint8 promotes to int; sum exact in int (max 510)
  * -> 255*255 = 65025 is int16 UB; the plan mandates the WIDENED
       alternative: uint16_t * uint16_t (max 65025, fits)
  & -> uint8 promotes to int; bitwise AND exact in int (max 255)
Python integers here are exact; the 4-hex emission width (0..65535)
covers every result of all three ops.

Unary sweep (UNCHANGED — per-value FNV is not a positional accumulator;
every value folds into the hash state): ops ~, -, +, ! (fixed order) x
v = 0..255; per value h = fnv(h, v); h = fnv4(h, r) with r = result as
u32: ~v -> (-1-v) mod 2^32; -v -> (-v) mod 2^32; +v -> v;
!v -> (v!=0)?0:1. Frame: 'U' + 4 x 8-hex + '!'.
Hash spec (shared contract, declared in the unary fixture + here):
  fnv(h, b) = ((h ^ b) * 16777619) mod 2^32;  seed = 2166136261
  fnv4(h, r) = fnv applied to r's 4 bytes, low first.

Tuple frame: 'T' + 65536 x 4-hex (r, x asc y asc) + '!'.

Pre-declared diagnostics (§3.1 style):
  SWEEP-DIAG: MATCH
  SWEEP-DIAG: OBSERVED-LENGTH:<n> expected <N>
  SWEEP-DIAG: OBSERVED-LENGTH:invalid-hex expected <N>
  SWEEP-DIAG: MISMATCH@<off>: expected <ee> observed <oo> [at ...]
Exit codes: 0 MATCH / 1 mismatch / 2 usage or self-test failure.
"""

import sys

FNV_P = 16777619
FNV_SEED = 2166136261
MOD = 1 << 32

UNARY_OPS = ["~", "-", "+", "!"]
PAIRS_OPS = ["+", "*", "&"]
TUPLE_OP_NUM = {"+": 1, "*": 2, "&": 3}


def fnv(h, b):
    return ((h ^ b) * FNV_P) % MOD


def fnv4(h, r):
    for shift in (0, 8, 16, 24):
        h = fnv(h, (r >> shift) & 0xFF)
    return h


# --------------------------------------------------------------------------
# expected values (independent re-derivation from C/target semantics)
# --------------------------------------------------------------------------


def unary_result(op, v):
    if op == "~":
        return (-1 - v) % MOD
    if op == "-":
        return (-v) % MOD
    if op == "+":
        return v % MOD
    if op == "!":
        return 0 if v != 0 else 1
    raise ValueError(op)


def unary_checksums():
    out = []
    for op in UNARY_OPS:
        h = FNV_SEED
        for v in range(256):
            h = fnv(h, v)
            h = fnv4(h, unary_result(op, v))
        out.append(h)
    return out


def pairs_result(op, x, y):
    """Target semantics (independent of the fixture — see module doc):
    u8 operands promote to int; + exact in int (max 510); * uses the
    mandated WIDENED u16*u16 route (255*255 = 65025 is int16 UB);
    & exact in int (max 255)."""
    if op == "+":
        return x + y
    if op == "*":
        return x * y
    if op == "&":
        return x & y
    raise ValueError(op)


def tuples_stream(op):
    parts = ["T"]
    for x in range(256):
        for y in range(256):
            parts.append("%04X" % pairs_result(op, x, y))
    parts.append("!")
    return "".join(parts)


def frame_unary():
    return "U" + "".join("%08X" % h for h in unary_checksums()) + "!"


# --------------------------------------------------------------------------
# comparator
# --------------------------------------------------------------------------


def compare(expected, observed_hex, locator=None):
    """Returns (rc, diag). rc 0 MATCH / 1 mismatch."""
    n = len(expected)
    try:
        obs = bytes.fromhex(observed_hex)
    except ValueError:
        return 1, ("SWEEP-DIAG: OBSERVED-LENGTH:invalid-hex expected %d" % n)
    if len(obs) != n:
        return 1, ("SWEEP-DIAG: OBSERVED-LENGTH:%d expected %d"
                   % (len(obs), n))
    e = expected.encode("ascii")
    for i in range(n):
        if obs[i] != e[i]:
            loc = ""
            if locator:
                loc = " [at %s]" % locator(i)
            return 1, ("SWEEP-DIAG: MISMATCH@%d: expected %c observed %c%s"
                       % (i, chr(e[i]), chr(obs[i]), loc))
    return 0, "SWEEP-DIAG: MATCH"


def _locate_tuples(off):
    if off <= 0:
        return "frame-start"
    if off >= 262145:
        return "frame-end"
    k = (off - 1) // 4
    return "pair-%d (x=%d,y=%d)" % (k, k // 256, k % 256)


# --------------------------------------------------------------------------
# self-test (independence controls)
# --------------------------------------------------------------------------


def self_test():
    fails = []

    def check(name, cond):
        if not cond:
            fails.append(name)

    # FNV-1a known answers (public test vectors) — unary spec
    check("fnv KAT 'a'", fnv(FNV_SEED, ord("a")) == 0xE40C292C)
    check("fnv empty", FNV_SEED == 2166136261)
    h = FNV_SEED
    for ch in "foobar":
        h = fnv(h, ord(ch))
    check("fnv KAT 'foobar'", h == 0xBF9CF968)

    # unary spot values (hand-computed)
    check("~0 = FFFFFFFF", unary_result("~", 0) == 0xFFFFFFFF)
    check("~255 = FE00...(-256)", unary_result("~", 255) == (-256) % MOD)
    check("-1 = FFFFFFFF", unary_result("-", 1) == 0xFFFFFFFF)
    check("!0 = 1", unary_result("!", 0) == 1)
    check("!5 = 0", unary_result("!", 5) == 0)

    # pairs spot values (hand-computed, target semantics — F01 design)
    check("255*255 = 65025 (widened)", pairs_result("*", 255, 255) == 65025)
    check("200+200 = 400", pairs_result("+", 200, 200) == 400)
    check("0xAB&0xCD = 0x89", pairs_result("&", 0xAB, 0xCD) == 0x89)
    # inline independent recomputation (different code path — explicit
    # arithmetic, NOT the pairs_result helper): 200*100 = 20000 = 4E20
    check("tuple inline 200*100 = 20000", 200 * 100 == 20000)
    check("tuple hex 4E20", "%04X" % (200 * 100) == "4E20")

    # frame shapes
    fu = frame_unary()
    check("unary frame shape", len(fu) == 34 and fu[0] == "U"
          and fu[-1] == "!")
    ft = tuples_stream("+")
    check("tuple frame shape", len(ft) == 262146 and ft[0] == "T"
          and ft[-1] == "!")
    # first/last pair spot values (x asc, y asc)
    check("tuple first 0+0", ft[1:5] == "0000")
    check("tuple second 0+1", ft[5:9] == "0001")
    check("tuple last 255+255", ft[-5:-1] == "01FE")
    check("tuple last 255*255 = 65025 = FE01",
          tuples_stream("*")[-5:-1] == "FE01")
    check("tuple last 255&255",
          tuples_stream("&")[-5:-1] == "00FF")

    # detector controls on DISPOSABLE copies (golden frames never mutated;
    # observed side is hex-encoded, as the CPU adapter delivers it)
    uh = fu.encode("ascii").hex()
    corrupted = uh[:10] + ("0" if uh[10] != "0" else "1") + uh[11:]
    rc, diag = compare(fu, corrupted)
    check("NC flip-nibble detected", rc == 1 and "MISMATCH@5" in diag)

    # COMPENSATING swap inside tuple mode: exchange two WHOLE result
    # tuples (frame: 'T' 1 byte + 4-hex pairs; hex-encoding doubles:
    # pair k occupies th[2+8k : 10+8k])
    t1 = ft[1:5]
    t2 = ft[5:9]
    check("tuple spot 0+0", t1 == "0000")
    check("tuple spot 0+1", t2 == "0001")
    th = ft.encode("ascii").hex()
    comp = th[:2] + th[10:18] + th[2:10] + th[18:]
    rc, diag = compare(ft, comp, locator=_locate_tuples)
    check("NC compensating-swap detected", rc == 1 and "MISMATCH@4" in diag
          and "pair-" in diag)

    # DUPLICATION: pair 0 emitted twice -> stream grows by 4 bytes
    # (compare() reports decoded BYTES: full frame = 262146 bytes;
    # pair k occupies th[2+8k : 10+8k])
    dup = th[:2] + th[2:10] + th[2:10] + th[10:]
    rc, diag = compare(ft, dup, locator=_locate_tuples)
    check("NC duplication detected", rc == 1
          and "OBSERVED-LENGTH:262150" in diag)

    # truncation
    rc, diag = compare(ft, th[:-2])
    check("NC truncation detected", rc == 1
          and "OBSERVED-LENGTH:262145" in diag)

    # malformed hex (non-hex char in the observed stream)
    rc, diag = compare(ft, th[:8] + "Z" + th[9:])
    check("NC malformed-hex detected", rc == 1 and "invalid-hex" in diag)

    if fails:
        for f in fails:
            print("SWEEP-ORACLE SELF-TEST FAIL: %s" % f, file=sys.stderr)
        print("sweep-oracle self-test: FAIL (%d)" % len(fails))
        return 1
    print("sweep-oracle self-test: PASS (independence + detector controls)")
    return 0


def main(argv):
    def usage():
        print("sweep-oracle: usage: unary --observed-hex HEX | "
              "tuples --op OP --observed-hex HEX [--observed-file PATH] | "
              "--self-test | emit unary | emit tuples OP", file=sys.stderr)
        return 2

    if not argv:
        return usage()
    if argv[0] == "--self-test":
        return self_test()
    if argv[0] == "emit":
        kind = argv[1] if len(argv) > 1 else ""
        if kind == "unary":
            print(frame_unary())
        elif kind == "tuples" and len(argv) > 2:
            print(tuples_stream(argv[2]))
        else:
            print("sweep-oracle: emit needs unary | tuples OP",
                  file=sys.stderr)
            return 2
        return 0
    mode = argv[0]
    op = None
    i = 0
    if mode == "tuples":
        if len(argv) < 3 or argv[1] not in ("--op",):
            return usage()
        op = argv[2]
        if op not in TUPLE_OP_NUM:
            return usage()
        i = 3
    elif mode != "unary":
        return usage()
    # observed side: --observed-hex HEX (argv; frames up to ~12 KB) or
    # --observed-file PATH (the 262 KB tuple frame exceeds ARG_MAX).
    # Flag position: tuples parses --op at argv[1..2] (i=3 -> flag at
    # argv[i]); unary leaves i=0 (flag at argv[i+1]).
    obs = None
    fp = i if mode == "tuples" else i + 1
    if fp + 1 < len(argv) and argv[fp] == "--observed-hex":
        obs = argv[fp + 1]
    elif fp + 1 < len(argv) and argv[fp] == "--observed-file":
        try:
            with open(argv[fp + 1]) as fh:
                obs = fh.read().strip()
        except OSError as ex:
            print("sweep-oracle: cannot read %s: %s" % (argv[fp + 1], ex),
                  file=sys.stderr)
            return 2
    if obs is None:
        return usage()
    if mode == "unary":
        expected, locator = frame_unary(), None
    else:
        expected, locator = tuples_stream(op), _locate_tuples
    rc, diag = compare(expected, obs, locator)
    print(diag)
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))