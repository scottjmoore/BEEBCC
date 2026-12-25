#!/usr/bin/env python3
"""BeebCC M9.3a-ii — sweep aggregator (STANDALONE, INDEPENDENT).

Plan §5 M9.3: "Cross-check the aggregator with an independent
implementation." This module imports NOTHING from the qual suite (no
evaluator, no gen_corpus) — the fixture C files are the implementation
under test; this oracle re-derives every checksum from the declared
hash spec with its own arithmetic. --self-test carries the FNV-1a
known-answer plus detector controls (nibble flip, ROW SWAP,
compensating tuple swap, truncation) proving the comparator catches
swapped rows / compensating errors (plan requirement).

Hash spec (shared contract, declared in both fixtures + here):
  fnv(h, b) = ((h ^ b) * 16777619) mod 2^32;  seed = 2166136261
  fnv4(h, r) = fnv applied to r's 4 bytes, low first.

Unary sweep: ops ~, -, +, ! (fixed order) x v = 0..255; per value
  h = fnv(h, v); h = fnv4(h, r)   with r = result as u32:
  ~v -> (-1-v) mod 2^32; -v -> (-v) mod 2^32; +v -> v; !v -> (v!=0)?0:1.
  Frame: 'U' + 4 x 8-hex + '!'.

Pairs sweep: ops +, *, & (fixed order); rows x = 0..255; per pair
  shift-1 accumulators a = (a*2+y), b = (b*2+r) mod 2^32; per row
  rh = fnv4(fnv4(SEED, a), b); per row end ot = fnv4(ot, rh);
  r: + -> x+y; * -> x*y (WIDENED u16*u16 — 255*255=65025 unrepresentable
  in the promoted int16; plan mandates the widened alternative);
  & -> x&y.
  Frame: 'P' + 3 x (256 x 8-hex + 8-hex) + '!'.
Tuple mode: 'T' + 65536 x 4-hex (r, x asc y asc) + '!'.

Pre-declared diagnostics (§3.1 style):
  SWEEP-DIAG: MATCH
  SWEEP-DIAG: OBSERVED-LENGTH:<n> expected <N>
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
# expected values (independent re-derivation)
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
    if op == "+":
        return x + y
    if op == "*":
        return x * y
    if op == "&":
        return x & y
    raise ValueError(op)


def pairs_checksums():
    """Returns {op: (row_hashes[256], total)}.

    Hash spec (mirrors fixtures/sweep-pairs.c): per pair shift-1
    accumulators a = (a*2 + y), b = (b*2 + r) mod 2^32 (positional
    streams; per-pair FNV measured >130M steps O0 — NMOS 32-bit shifts
    are the cost driver); per row rh = fnv4(fnv4(SEED, a), b); per row
    end ot = fnv4(ot, rh)."""
    out = {}
    for op in PAIRS_OPS:
        rows = []
        tot = FNV_SEED
        for x in range(256):
            a = FNV_SEED
            b = FNV_SEED
            for y in range(256):
                a = (a * 2 + y) % MOD
                b = (b * 2 + pairs_result(op, x, y)) % MOD
            rh = fnv4(fnv4(FNV_SEED, a), b)
            rows.append(rh)
            tot = fnv4(tot, rh)
        out[op] = (rows, tot)
    return out


def tuples_stream(op):
    parts = ["T"]
    for x in range(256):
        for y in range(256):
            parts.append("%04X" % pairs_result(op, x, y))
    parts.append("!")
    return "".join(parts)


def frame_unary():
    return "U" + "".join("%08X" % h for h in unary_checksums()) + "!"


def frame_pairs():
    cs = pairs_checksums()
    parts = ["P"]
    for op in PAIRS_OPS:
        rows, tot = cs[op]
        parts.append("".join("%08X" % r for r in rows))
        parts.append("%08X" % tot)
    parts.append("!")
    return "".join(parts)


# --------------------------------------------------------------------------
# comparator
# --------------------------------------------------------------------------


def _locate_pairs(off):
    """off = byte offset into the pairs frame -> (op, row) label."""
    if off <= 0:
        return "frame-start"
    if off >= 6169:
        return "frame-end"
    body = off - 1                      # after 'P'
    op_idx = body // 2056
    within = body % 2056
    if within >= 2048:
        return "op-%s total" % PAIRS_OPS[op_idx]
    return "op-%s row-%d" % (PAIRS_OPS[op_idx], within // 8)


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


# --------------------------------------------------------------------------
# self-test (independence controls)
# --------------------------------------------------------------------------


def self_test():
    fails = []

    def check(name, cond):
        if not cond:
            fails.append(name)

    # FNV-1a known answers (public test vectors)
    # FNV-1a("a") = 0xE40C292C starting from the offset basis:
    check("fnv KAT 'a'", fnv(FNV_SEED, ord("a")) == 0xE40C292C)
    # FNV-1a("") = offset basis (no bytes applied)
    check("fnv empty", FNV_SEED == 2166136261)
    # FNV-1a("foobar") = 0xBF9CF968
    h = FNV_SEED
    for ch in "foobar":
        h = fnv(h, ord(ch))
    check("fnv KAT 'foobar'", h == 0xBF9CF968)

    # spot values (hand-computed)
    check("~0 = FFFFFFFF", unary_result("~", 0) == 0xFFFFFFFF)
    check("~255 = FE00...(-256)", unary_result("~", 255) == (-256) % MOD)
    check("-1 = FFFFFFFF", unary_result("-", 1) == 0xFFFFFFFF)
    check("!0 = 1", unary_result("!", 0) == 1)
    check("!5 = 0", unary_result("!", 5) == 0)
    check("255*255 = 65025 (widened)", pairs_result("*", 255, 255) == 65025)
    check("200+200 = 400", pairs_result("+", 200, 200) == 400)
    check("0xAB&0xCD = 0x89", pairs_result("&", 0xAB, 0xCD) == 0x89)

    # inline independent recomputation of pairs row 0 op '+' (different
    # code path from the helpers — explicit arithmetic; spec: per pair
    # a = (a*2 + y), b = (b*2 + r=y); rh = fnv4(fnv4(SEED, a), b))
    a = FNV_SEED
    b = FNV_SEED
    for y in range(256):
        a = (a * 2 + y) % MOD
        b = (b * 2 + y) % MOD
    rh_inline = fnv4(fnv4(FNV_SEED, a), b)
    check("pairs row0 '+' inline recompute",
          rh_inline == pairs_checksums()["+"][0][0])

    # frame shapes
    fu = frame_unary()
    check("unary frame shape", len(fu) == 34 and fu[0] == "U"
          and fu[-1] == "!")
    fp = frame_pairs()
    check("pairs frame shape", len(fp) == 6170 and fp[0] == "P"
          and fp[-1] == "!")

    # detector controls on DISPOSABLE copies (golden frames never mutated;
    # observed side is hex-encoded, as the CPU adapter delivers it)
    so_locate = _locate_pairs
    uh = fu.encode("ascii").hex()
    corrupted = uh[:10] + ("0" if uh[10] != "0" else "1") + uh[11:]
    rc, diag = compare(fu, corrupted)
    check("NC flip-nibble detected", rc == 1 and "MISMATCH@5" in diag)

    # ROW SWAP: swap rows 3 and 7 of op '+' in a disposable pairs frame
    # (op '+' rows start at hex offset 2 = 1 byte 'P'; each row 16 hex)
    ph = fp.encode("ascii").hex()
    r3 = ph[2 + 3 * 16: 2 + 4 * 16]
    r7 = ph[2 + 7 * 16: 2 + 8 * 16]
    swapped = ph[:2 + 3 * 16] + r7 + ph[2 + 4 * 16: 2 + 7 * 16] + r3 \
        + ph[2 + 8 * 16:]
    rc, diag = compare(fp, swapped, locator=so_locate)
    check("NC row-swap detected", rc == 1 and "row-" in diag)

    # COMPENSATING swap inside tuple mode: exchange two WHOLE result
    # tuples (frame: 'T' 1 byte + 4-hex pairs; hex-encoding doubles:
    # pair k occupies th[2+8k : 10+8k])
    ft = tuples_stream("+")
    t1 = ft[1:5]
    t2 = ft[5:9]
    check("tuple spot 0+0", t1 == "0000")
    check("tuple spot 0+1", t2 == "0001")
    th = ft.encode("ascii").hex()
    comp = th[:2] + th[10:18] + th[2:10] + th[18:]
    rc, diag = compare(ft, comp, locator=_locate_tuples)
    check("NC compensating-swap detected", rc == 1 and "MISMATCH@4" in diag
          and "pair-" in diag)

    # truncation
    rc, diag = compare(fp, ph[:-2])
    check("NC truncation detected", rc == 1 and "OBSERVED-LENGTH:6169"
          in diag)

    if fails:
        for f in fails:
            print("SWEEP-ORACLE SELF-TEST FAIL: %s" % f, file=sys.stderr)
        print("sweep-oracle self-test: FAIL (%d)" % len(fails))
        return 1
    print("sweep-oracle self-test: PASS (independence + detector controls)")
    return 0


def _locate_tuples(off):
    if off <= 0:
        return "frame-start"
    if off >= 262145:
        return "frame-end"
    k = (off - 1) // 4
    return "pair-%d (x=%d,y=%d)" % (k, k // 256, k % 256)


def main(argv):
    def usage():
        print("sweep-oracle: usage: unary|pairs --observed-hex HEX | "
              "tuples --op OP --observed-hex HEX | --self-test | "
              "emit unary|pairs|tuples:OP", file=sys.stderr)
        return 2

    if not argv:
        return usage()
    if argv[0] == "--self-test":
        return self_test()
    if argv[0] == "emit":
        kind = argv[1] if len(argv) > 1 else ""
        if kind == "unary":
            print(frame_unary())
        elif kind == "pairs":
            print(frame_pairs())
        elif kind == "tuples" and len(argv) > 2:
            print(tuples_stream(argv[2]))
        else:
            print("sweep-oracle: emit needs unary|pairs|tuples:OP",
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
    elif mode not in ("unary", "pairs"):
        return usage()
    # observed side: --observed-hex HEX (argv; frames up to ~12 KB) or
    # --observed-file PATH (the 262 KB tuple frame exceeds ARG_MAX).
    # Flag position: tuples parses --op at argv[1..2] (i=3 -> flag at
    # argv[i]); unary/pairs leave i=0 (flag at argv[i+1]).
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
    elif mode == "pairs":
        expected, locator = frame_pairs(), _locate_pairs
    else:
        expected, locator = tuples_stream(op), _locate_tuples
    rc, diag = compare(expected, obs, locator)
    print(diag)
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))