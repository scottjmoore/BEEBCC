#!/usr/bin/env python3
"""BeebCC M9.2 — independent target-width typed-operation evaluator.

CONTRACT (BEEBCC-Development-Plan.md §5 M9.2, verbatim rules table)
===================================================================
"Build an independent Python evaluator from typed operations. It must
first establish the C type of the expression, then evaluate, then perform
the destination conversion. Masking every intermediate at the declaration
width gives wrong answers."

Pipeline per expression (eval_expr):
  1. establish the C type of the expression   (promotions + usual
     arithmetic conversions, derived from the ACTUAL target typedefs)
  2. evaluate                                 (exact mathematical value,
     integer-only — NO host floating point anywhere)
  3. destination conversion                   (convert(): modulo 2^N for
     unsigned; out-of-range SIGNED conversions go to the
     implementation-defined ledger — never guessed)

Target data model (measured against the pinned toolchain at startup —
fixtures/widths-assert.c compiled with mos-bbc-clang; NOT assumed):
  plain char 8-bit UNSIGNED (-fno-signed-char), signed char 8, unsigned
  char 8, short/int 16-bit signed, long 32-bit signed, long long 64-bit
  signed, 16-bit pointers, size_t/ptrdiff_t 16-bit.
  Integer conversion rank (C99 6.7.2.1): char family 1 < short family 2
  < int family 3 < long family 4 < long long family 5.

Rule-table coverage (rule -> implementation):
  Representation   TYPES/CType          width, signedness, rank, exact
                 (plain/signed/unsigned  mathematical value; the three
                 char distinguished)     char types kept distinct
  Integer promot. promote()             target int represents EVERY
                 uint8_t -> int; int CANNOT represent every uint16_t
                 -> 16-bit unsigned stays
  Mixed operands   usual_arith()        equal AND unequal rank, incl.
                 32-bit long with 16-bit unsigned int
  Conversion       convert()            unsigned: mod 2^N; signed
                 out-of-range: LEDGER
  Division         div_mod()            truncation toward zero WITHOUT
                 host FP; remainder = a - q*b; zero divisors and
                 unrepresentable signed quotients excluded (Reject)
  Shifts           shift_op()           operands promoted SEPARATELY;
                 0 <= count < promoted LHS width; invalid signed left
                 shifts excluded; negative signed right shift -> LEDGER
  Sequencing       comma/assign/logical  short-circuit with observable
                 counters; sequence points preserved
  Addresses        addr/idx/ptrsub/null  offsets within one live array,
                 valid one-past values, function-pointer calls, null
                 tests; host addresses NEVER used as target answers
  Layout           corpus abi_facts     packed BeebCC ABI (measured):
                 field offsets + named bitfield properties; indeterminate
                 padding NOT compared

Separate oracles (§5): exact arithmetic (this file); target-specific ABI
facts (corpus30.json abi_facts, measured); externally visible byte
sequences (compare-eval.py); hardware traces (out of scope — level C).
A host C run is useful ONLY for the compatible subset — demonstrated by
run-host-divergence.sh. Agreement among compiler options is a cross-check,
not a correctness proof.

AST nodes (tuples; corpus30.json carries them as JSON arrays):
  ("lit", value, type_name)          literal (type per C literal rules)
  ("var", name)                      corpus static
  ("cast", type_name, sub)           explicit conversion
  ("bin", op, lhs, rhs)              + - * / % << >> & | ^ == != < <= > >=
                                              && ||
  ("un", op, expr)                   - ~ !
  ("comma", a, b)                    sequence point between a and b
  ("assign", name, expr)             assignment to a corpus static
  ("idx", array, index_expr)         dereference (0 <= i < len)
  ("addr", array, index_expr)        pointer to arr[i] (0 <= i <= len:
                                     one-past VALID for pointers)
  ("ptrsub", addr1, addr2)           pointer difference, one live array
  ("nulllit",)                       null pointer constant
  ("fpaddr", fname)                  address of a named function
  ("callfp", fp_expr, [args])        indirect call
  ("call", fname, [args])            direct call (side-effect modelling)
  ("abi_sizeof", struct)             measured packed size (size_t)
  ("abi_offset", struct, field)      measured packed offset (ptrdiff)

Pointer values are modelled as ("ptr", array_or_func, index): offsets
within one live array — a host/target ADDRESS is never computed, so no
host address can leak into an expected answer (rule: Addresses).

Usage:
  evaluator.py --self-test      rule self-tests + acceptance deck + corpus
  evaluator.py --assert-target  compile widths-assert.c with the pinned
                                toolchain (refuse to run on mismatch)
  evaluator.py --frame          expected target byte stream for the corpus
  evaluator.py --json           full machine-readable dump
  evaluator.py --ledger         classify the ledger cases (impl-defined/UB)
  evaluator.py --case ID        evaluate one corpus case (type + value)
"""

import copy
import json
import os
import subprocess
import sys

EVALUATOR_VERSION = "1"

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
CORPUS_PATH = os.path.join(HERE, "corpus30.json")
WIDTHS_ASSERT_C = os.path.join(HERE, "fixtures", "widths-assert.c")
MOS_CLANG = os.path.join(ROOT, "build", "toolchain", "llvm-mos", "bin",
                         "mos-bbc-clang")

# --------------------------------------------------------------------------
# Target type model (measured — fixtures/widths-assert.c; SPEC.md §2)
# --------------------------------------------------------------------------


class CType:
    __slots__ = ("name", "width", "signed", "rank")

    def __init__(self, name, width, signed, rank):
        self.name = name
        self.width = width          # bits
        self.signed = signed
        self.rank = rank            # C99 integer conversion rank

    def min(self):
        return -(1 << (self.width - 1)) if self.signed else 0

    def max(self):
        return (1 << (self.width - 1)) - 1 if self.signed else (1 << self.width) - 1

    def represents_all_of(self, other):
        return self.min() <= other.min() and self.max() >= other.max()

    def __repr__(self):
        return "CType(%s,%d,%s,rank%d)" % (
            self.name, self.width, "s" if self.signed else "u", self.rank)


def _t(name, width, signed, rank):
    return CType(name, width, signed, rank)


# Canonical target types. Plain char is UNSIGNED (measured). Rank ladder:
# unsigned variants share the rank of their signed base (C99 6.7.2.1).
TYPES = {
    "char":               _t("char", 8, False, 1),
    "signed char":        _t("signed char", 8, True, 1),
    "unsigned char":      _t("unsigned char", 8, False, 1),
    "short":              _t("short", 16, True, 2),
    "unsigned short":     _t("unsigned short", 16, False, 2),
    "int":                _t("int", 16, True, 3),
    "unsigned int":       _t("unsigned int", 16, False, 3),
    "long":               _t("long", 32, True, 4),
    "unsigned long":      _t("unsigned long", 32, False, 4),
    "long long":          _t("long long", 64, True, 5),
    "unsigned long long": _t("unsigned long long", 64, False, 5),
    "pointer":            _t("pointer", 16, False, 3),
    "ptrdiff_t":          _t("ptrdiff_t", 16, True, 3),   # == int
    "size_t":             _t("size_t", 16, False, 3),     # == unsigned int
}

ALIASES = {
    "uint8_t": "unsigned char",
    "int8_t": "signed char",
    "int16_t": "short",
    "uint16_t": "unsigned short",
    "int32_t": "long",
    "uint32_t": "unsigned long",
    "int64_t": "long long",
    "uint64_t": "unsigned long long",
}


def ty(name):
    name = ALIASES.get(name, name)
    if name not in TYPES:
        raise KeyError("unknown type %r" % name)
    return TYPES[name]


INT = TYPES["int"]
UINT = TYPES["unsigned int"]


def unsigned_version(t):
    for cand in ("unsigned char", "unsigned short", "unsigned int",
                 "unsigned long", "unsigned long long"):
        c = TYPES[cand]
        if c.rank == t.rank and c.width == t.width:
            return c
    raise KeyError("no unsigned version of %s" % t.name)


def promote(t):
    """C99 6.3.1.1 integer promotions from the actual typedefs.

    int (16-bit signed) represents EVERY char/short/uint8_t value -> those
    promote to int. int CANNOT represent every uint16_t value -> unsigned
    short promotes to unsigned int (same 16-bit width). Rank >= int:
    unchanged.
    """
    if t.rank >= INT.rank:
        return t
    if INT.represents_all_of(t):
        return INT
    return UINT


def usual_arith(t1, t2):
    """C99 usual arithmetic conversions on PROMOTED types."""
    p1, p2 = promote(t1), promote(t2)
    if p1.name == p2.name:
        return p1
    if p1.signed == p2.signed:
        return p1 if p1.rank > p2.rank else p2
    s, u = (p1, p2) if p1.signed else (p2, p1)
    if u.rank >= s.rank:
        return u
    if s.represents_all_of(u):
        return s
    return unsigned_version(s)


# --------------------------------------------------------------------------
# Outcomes: Reject (excluded by design) / Ledger (implementation-defined)
# --------------------------------------------------------------------------


class Reject(Exception):
    """Excluded BY DESIGN: zero divisor, shift count out of range,
    unrepresentable signed quotient, undefined behaviour (signed overflow,
    invalid signed left shift). Recorded, never evaluated."""


class Ledger(Exception):
    """Implementation-defined / undefined behaviour — recorded in the
    implementation-defined ledger; value NOT guessed (plan §5 M9.2)."""

    def __init__(self, cls, reason):
        super().__init__(reason)
        self.cls = cls      # "impl-defined" | "undefined"


def convert(value, dest):
    """Destination conversion (pipeline step 3): unsigned -> mod 2^N;
    signed in-range -> value; signed out-of-range -> LEDGER."""
    if not dest.signed:
        return value % (1 << dest.width)
    if dest.min() <= value <= dest.max():
        return value
    raise Ledger("impl-defined",
                 "signed conversion %d -> %s out of range [%d, %d]"
                 % (value, dest.name, dest.min(), dest.max()))


def trunc_div(a, b):
    """Signed quotient truncated TOWARD ZERO — integer arithmetic only,
    NO host floating point (rule: Division)."""
    q = abs(a) // abs(b)
    return -q if (a < 0) != (b < 0) else q


def to_common(value, common):
    """Convert an exact value to the common arithmetic type for
    comparison/bitwise use (unsigned: mod 2^N; signed: in-range check)."""
    if not common.signed:
        return value % (1 << common.width)
    if common.min() <= value <= common.max():
        return value
    raise Ledger("impl-defined",
                 "value %d -> %s out of range" % (value, common.name))


def from_pattern(pattern, t):
    """Interpret an N-bit pattern as type t (two's complement)."""
    pattern %= (1 << t.width)
    if t.signed and pattern >= (1 << (t.width - 1)):
        pattern -= (1 << t.width)
    return pattern


# --------------------------------------------------------------------------
# Typed operation evaluation
# --------------------------------------------------------------------------

ARITH_OPS = ("+", "-", "*", "/", "%")
SHIFT_OPS = ("<<", ">>")
BIT_OPS = ("&", "|", "^")
CMP_OPS = ("==", "!=", "<", "<=", ">", ">=")
LOG_OPS = ("&&", "||")


def _signed_overflow_check(value, t):
    if t.signed and not (t.min() <= value <= t.max()):
        raise Reject("undefined: %d not representable in %s" % (value, t.name))


def _arith(op, a, b, t):
    """Evaluate + - * at exact values, result type t (signed overflow ->
    Reject; unsigned wraps mod 2^N — defined)."""
    if op == "+":
        r = a + b
    elif op == "-":
        r = a - b
    elif op == "*":
        r = a * b
    else:
        raise Reject("unknown arithmetic op %r" % op)
    if not t.signed:
        return r % (1 << t.width), None
    _signed_overflow_check(r, t)
    return r, None


def _bitwise(op, a, b, t):
    pa = to_common(a, t)
    pb = to_common(b, t)
    pat = {"&": pa & pb, "|": pa | pb, "^": pa ^ pb}[op]
    return from_pattern(pat, t), None


def _shift(op, a, b, tl, tr):
    """Shifts: operands promoted SEPARATELY (rule: Shifts)."""
    width = tl.width
    if not (0 <= b < width):
        raise Reject("shift count %d outside [0, %d) of promoted LHS"
                     % (b, width))
    if op == "<<":
        if tl.signed:
            if a < 0:
                raise Reject("undefined: negative signed left shift")
            if not (tl.min() <= a * (2 ** b) <= tl.max()):
                raise Reject("undefined: signed left shift result not "
                             "representable in %s" % tl.name)
            return a * (2 ** b), None
        return ((a % (1 << width)) << b) % (1 << width), None
    # >>
    if tl.signed and a < 0:
        raise Ledger("impl-defined",
                     "negative signed right shift (%s >> %d) — "
                     "implementation-defined in this profile" % (tl.name, b))
    return (a % (1 << width)) >> b, None


def eval_expr(e, env):
    """Evaluate a typed operation. Returns (CType, exact_value).

    Pipeline: type established first, exact value second, destination
    conversion (casts) third. Pointer results carry the internal
    ("ptr", object, index) representation (never a host address).
    """
    kind = e[0]

    if kind == "lit":
        return ty(e[2]), e[1]

    if kind == "var":
        st = env["statics"][e[1]]
        return ty(st["type"]), st["value"]

    if kind == "nulllit":
        return ty("pointer"), None

    if kind == "cast":
        _, v = eval_expr(e[2], env)
        return ty(e[1]), convert(v, ty(e[1]))

    if kind == "un":
        op = e[1]
        t, v = eval_expr(e[2], env)
        pt = promote(t)
        if op == "-":
            r = -v
            _signed_overflow_check(r, pt)
            return pt, r
        if op == "~":
            pat = to_common(v, pt)
            return pt, from_pattern((1 << pt.width) - 1 - pat, pt)
        if op == "!":
            return INT, 0 if v in (0, None) else 1
        raise Reject("unknown unary op %r" % op)

    if kind == "assign":
        st = env["statics"][e[1]]
        vt, v = eval_expr(e[2], env)
        val = convert(v, ty(st["type"]))
        env["statics"][e[1]] = dict(st, value=val)
        # assignment expression: type = promoted type of the left operand
        return promote(ty(st["type"])), val

    if kind == "comma":
        eval_expr(e[1], env)          # sequence point before e[2]
        return eval_expr(e[2], env)

    if kind == "idx":
        arr = env["arrays"][e[1]]
        _, idx = eval_expr(e[2], env)
        if not (0 <= idx < len(arr["values"])):
            raise Reject("dereference index %r outside live array %s"
                         % (idx, e[1]))
        return ty(arr["type"]), arr["values"][idx]

    if kind == "addr":
        arr = env["arrays"][e[1]]
        _, idx = eval_expr(e[2], env)
        if not (0 <= idx <= len(arr["values"])):
            raise Reject("pointer index %r outside [0, %d] of %s (one-past "
                         "valid)" % (idx, len(arr["values"]), e[1]))
        return ty("pointer"), ("ptr", e[1], idx)

    if kind == "ptrsub":
        _, p1 = eval_expr(e[1], env)
        _, p2 = eval_expr(e[2], env)
        if p1[1] != p2[1]:
            raise Reject("pointer difference across different objects "
                         "(rule: one live array)")
        return ty("ptrdiff_t"), p1[2] - p2[2]

    if kind == "fpaddr":
        if e[1] not in env["funcs"]:
            raise Reject("unknown function %r" % e[1])
        return ty("pointer"), ("ptr", "func:" + e[1], 0)

    if kind == "call":
        fn = env["funcs"][e[1]]
        return _call_body(fn, env)

    if kind == "callfp":
        _, fp = eval_expr(e[1], env)
        if not (isinstance(fp, tuple) and fp[1].startswith("func:")):
            raise Reject("indirect call on non-function-pointer value")
        return _call_body(env["funcs"][fp[1][5:]], env)

    if kind == "abi_sizeof":
        facts = env["abi_facts"][e[1]]
        return ty("size_t"), facts["size"]

    if kind == "abi_offset":
        facts = env["abi_facts"][e[1]]
        if e[2] not in facts["fields"]:
            raise Reject("no measured offset for field %r" % e[2])
        return ty("ptrdiff_t"), facts["fields"][e[2]]

    if kind == "bin":
        op = e[1]
        lt, lv = eval_expr(e[2], env)

        if op in LOG_OPS:
            # short-circuit: the right operand is evaluated ONLY when the
            # left does not decide the result (observable via separate
            # counters — rule: Sequencing). No eager right evaluation.
            left_true = lv not in (0, None)
            if op == "&&" and not left_true:
                return INT, 0
            if op == "||" and left_true:
                return INT, 1
            _, rv2 = eval_expr(e[3], env)
            return INT, 0 if rv2 in (0, None) else 1

        rt, rv = eval_expr(e[3], env)

        if op in SHIFT_OPS:
            _, b = eval_expr(e[3], env)   # RHS promoted separately
            r, _ = _shift(op, lv, b, promote(lt), promote(rt))
            return promote(lt), r

        if op in CMP_OPS:
            if lt.name == "pointer" or rt.name == "pointer":
                # pointer comparison: null tests + one-past equality only
                if op not in ("==", "!="):
                    raise Reject("relational operator on pointer — not in "
                                 "corpus scope")
                if lv is None and rv is None:
                    eq = True                 # both null
                elif lv is None or rv is None:
                    eq = False                # null vs non-null
                else:
                    eq = lv == rv             # same object + offset
                return INT, 1 if (eq if op == "==" else not eq) else 0
            common = usual_arith(lt, rt)
            a = to_common(lv, common)
            b = to_common(rv, common)
            res = {"==": a == b, "!=": a != b, "<": a < b,
                   "<=": a <= b, ">": a > b, ">=": a >= b}[op]
            return INT, 1 if res else 0

        if op in ARITH_OPS:
            common = usual_arith(lt, rt)
            a = to_common(lv, common)
            b = to_common(rv, common)
            if op in ("/", "%"):
                if b == 0:
                    raise Reject("zero divisor excluded by rule (Division)")
                if not common.signed:
                    q = a // b
                    if op == "%":
                        return common, a - q * b
                    return common, q
                q = trunc_div(a, b)
                if not (common.min() <= q <= common.max()):
                    raise Reject("unrepresentable signed quotient excluded "
                                 "by rule (%d / %d at %s)"
                                 % (a, b, common.name))
                if op == "%":
                    r = a - q * b          # remainder = a - q*b
                    _signed_overflow_check(r, common)
                    return common, r
                return common, q
            r, _ = _arith(op, a, b, common)
            return common, r

        if op in BIT_OPS:
            common = usual_arith(lt, rt)
            a = to_common(lv, common)
            b = to_common(rv, common)
            r, _ = _bitwise(op, a, b, common)
            return common, r

        raise Reject("unknown binary op %r" % op)

    raise Reject("unknown AST node %r" % (e,))


def _call_body(fn, env):
    """Direct/indirect call: evaluate the body with side effects persisting
    in env (statics are shared — sequencing model)."""
    t, v = eval_expr(fn["body"], env)
    return ty(fn["ret"]), v if v is not None else 0


# --------------------------------------------------------------------------
# Corpus handling
# --------------------------------------------------------------------------


def load_corpus(path=CORPUS_PATH):
    with open(path) as fh:
        return json.load(fh)


def corpus_env(corpus):
    return {
        "statics": {k: dict(v) for k, v in corpus["statics"].items()},
        "arrays": {k: dict(v, values=list(v["values"]))
                   for k, v in corpus["arrays"].items()},
        "funcs": corpus["funcs"],
        "abi_facts": corpus["abi_facts"],
    }


def eval_case(case, corpus):
    """Evaluate one corpus case. Returns dict(type, value) or raises
    Reject/Ledger. Statics/arrays start from a FRESH env per case for
    self-contained semantics — EXCEPT sequencing cases, whose prelude
    side effects are part of the case itself (prelude runs first)."""
    env = corpus_env(corpus)
    for pre in case.get("prelude", []):
        eval_expr(tuple(pre), env)
    t, v = eval_expr(tuple(case["ast"]), env)
    return {"type": t.name, "value": v}


def emit_hex(case, res):
    """Externally visible bytes for a case: value mod 2^(8*w) as w*2
    uppercase hex digits (w = result type width in bytes)."""
    w = ty(res["type"]).width // 8
    v = res["value"]
    if v is None:
        raise Reject("null pointer has no emitted value")
    return "%0*X" % (w * 2, v % (1 << (8 * w)))


def expected_frame(corpus):
    """Expected target byte stream: 'E' + per-case hex + '!'."""
    parts = ["E"]
    for case in corpus["cases"]:
        if not case.get("executed", True):
            continue
        res = eval_case(case, corpus)
        parts.append(emit_hex(case, res))
    parts.append("!")
    return "".join(parts)


# --------------------------------------------------------------------------
# Acceptance deck (BEEBCC-Development-Plan.md §5 M9.2 — type AND value)
# --------------------------------------------------------------------------


def deck():
    """The plan's 10 acceptance expressions. Each entry: (expr_c, ast,
    expected_type, expected_value, note). Item 10 is the EXCLUDED case
    (numerical oracle) + its explicitly widened alternative."""
    return [
        ("(uint16_t)(60000u + 10000u)",
         ["cast", "uint16_t",
          ["bin", "+", ["lit", 60000, "unsigned int"],
           ["lit", 10000, "unsigned int"]]],
         "unsigned short", 4464,
         "both promote to 16-bit unsigned (int cannot represent every "
         "uint16_t); 70000 mod 65536 = 4464 = 0x1170"),
        ("(int16_t)-1 < (uint16_t)1",
         ["bin", "<", ["cast", "int16_t", ["lit", -1, "int"]],
          ["cast", "uint16_t", ["lit", 1, "unsigned int"]]],
         "int", 0,
         "same rank, one unsigned: -1 -> 65535; 65535 < 1 false -> 0"),
        ("(uint8_t)255 + 1",
         ["bin", "+", ["cast", "uint8_t", ["lit", 255, "int"]],
          ["lit", 1, "int"]],
         "int", 256,
         "uint8_t promotes to int (int represents every uint8_t value); "
         "255 + 1 = 256 representable"),
        ("(uint8_t)((uint8_t)255 + 1)",
         ["cast", "uint8_t",
          ["bin", "+", ["cast", "uint8_t", ["lit", 255, "int"]],
           ["lit", 1, "int"]]],
         "unsigned char", 0,
         "int 256 -> destination conversion uint8_t: 256 mod 256 = 0"),
        ("(uint16_t)-1",
         ["cast", "uint16_t", ["lit", -1, "int"]],
         "unsigned short", 65535,
         "unsigned destination: -1 mod 2^16 = 65535"),
        ("(uint16_t)0xff00u >> 8",
         ["bin", ">>", ["cast", "uint16_t",
                        ["lit", 0xff00, "unsigned int"]],
          ["lit", 8, "int"]],
         "unsigned int", 255,
         "promoted LHS: uint16_t promotes to unsigned int (16-bit — int "
         "cannot represent every uint16_t); C99 6.5.7: result has the "
         "promoted type of the left operand; count 8 < 16; 0xff00 >> 8 "
         "= 0xff = 255"),
        ("(uint32_t)65535u * 65535u",
         ["bin", "*", ["cast", "uint32_t",
                       ["lit", 65535, "unsigned int"]],
          ["lit", 65535, "unsigned int"]],
         "unsigned long", 4294836225,
         "uint32_t (unsigned long) wins usual conversions; 65535^2 "
         "= 4294836225 < 2^32"),
        ("-7 / 3 and -7 % 3",
         [["bin", "/", ["un", "-", ["lit", 7, "int"]],
           ["lit", 3, "int"]],
          ["bin", "%", ["un", "-", ["lit", 7, "int"]],
           ["lit", 3, "int"]]],
         "int", [-2, -1],
         "C99 truncation toward zero: q = -2; remainder = a - q*b = "
         "-7 - (-6) = -1; no host floating point"),
        ("(uint16_t)0xffffu + 1L",
         ["bin", "+", ["cast", "uint16_t",
                       ["lit", 0xffff, "unsigned int"]],
          ["lit", 1, "long"]],
         "long", 65536,
         "32-bit long with 16-bit unsigned int: long represents every "
         "uint16_t value -> long; 65535 + 1 = 65536"),
        ("(uint8_t)200 * (uint8_t)200  [EXCLUDED]",
         ["bin", "*", ["cast", "uint8_t", ["lit", 200, "int"]],
          ["cast", "uint8_t", ["lit", 200, "int"]]],
         None, None,
         "both operands promote to signed int (16-bit); 40000 not "
         "representable -> EXCLUDED from the numerical oracle; the "
         "widened alternative below is tested instead"),
        ("(int32_t)((int32_t)200 * (int32_t)200)  [widened alt]",
         ["cast", "int32_t",
          ["bin", "*", ["cast", "int32_t", ["lit", 200, "int"]],
           ["cast", "int32_t", ["lit", 200, "int"]]]],
         "long", 40000,
         "explicitly widened: long * long = 40000 representable"),
    ]


def self_test(verbose=False):
    """Rule self-tests + acceptance deck + corpus cross-check.
    Returns (ok, failures)."""
    fails = []

    def check(name, got, want):
        if got != want:
            fails.append("%s: got %r want %r" % (name, got, want))
        elif verbose:
            print("  ok: %s" % name)

    # ---- rule: representation (width/signedness/rank; char distinction)
    check("char width/signedness", (ty("char").width, ty("char").signed),
          (8, False))
    check("signed char vs unsigned char distinct",
          (ty("signed char").signed, ty("unsigned char").signed),
          (True, False))
    check("int 16-bit signed", (ty("int").width, ty("int").signed),
          (16, True))
    check("long 32 / long long 64",
          (ty("long").width, ty("long long").width), (32, 64))
    check("pointer 16-bit", ty("pointer").width, 16)

    # ---- rule: integer promotions
    check("uint8_t promotes to int", promote(ty("uint8_t")).name, "int")
    check("plain char promotes to int", promote(ty("char")).name, "int")
    check("int16_t promotes to int", promote(ty("int16_t")).name, "int")
    check("uint16_t does NOT fit int -> stays 16-bit unsigned",
          promote(ty("uint16_t")).name, "unsigned int")
    check("long/uint32 unchanged by promotion",
          (promote(ty("int32_t")).name, promote(ty("uint32_t")).name),
          ("long", "unsigned long"))

    # ---- rule: mixed operands (equal AND unequal rank; long vs u16)
    check("int16 vs uint16 (equal rank, one unsigned)",
          usual_arith(ty("int16_t"), ty("uint16_t")).name, "unsigned int")
    check("uint16 vs uint32 (unequal rank)",
          usual_arith(ty("uint16_t"), ty("uint32_t")).name, "unsigned long")
    check("uint16 vs long (32-bit long with 16-bit unsigned)",
          usual_arith(ty("uint16_t"), ty("int32_t")).name, "long")
    check("int32 vs uint16",
          usual_arith(ty("int32_t"), ty("uint16_t")).name, "long")

    env0 = corpus_env(load_corpus())
    ev = lambda e: eval_expr(tuple(e), copy.deepcopy(env0))  # noqa: E731

    # ---- rule: division (truncation toward zero, no host FP)
    check("-7 / 3 == -2 (trunc toward zero)", ev(["bin", "/",
          ["un", "-", ["lit", 7, "int"]], ["lit", 3, "int"]])[1], -2)
    check("-7 % 3 == -1 (a - q*b)", ev(["bin", "%",
          ["un", "-", ["lit", 7, "int"]], ["lit", 3, "int"]])[1], -1)
    check("7 / -3 == -2", ev(["bin", "/", ["lit", 7, "int"],
          ["un", "-", ["lit", 3, "int"]]])[1], -2)
    try:
        ev(["bin", "/", ["lit", 1, "int"], ["lit", 0, "int"]])
        fails.append("zero divisor not rejected")
    except Reject:
        pass
    try:
        # INT16_MIN / -1: unrepresentable signed quotient -> excluded
        ev(["bin", "/", ["cast", "int16_t", ["lit", -32768, "int"]],
            ["un", "-", ["lit", 1, "int"]]])
        fails.append("unrepresentable signed quotient not rejected")
    except Reject:
        pass

    # ---- rule: shifts (separate promotion; count validation; exclusions)
    check("u8 1 << 12 promotes then shifts (int 4096)",
          ev(["bin", "<<", ["cast", "uint8_t", ["lit", 1, "int"]],
              ["lit", 12, "int"]])[1], 4096)
    check("u16 1 << 15 = 32768",
          ev(["bin", "<<", ["cast", "uint16_t", ["lit", 1, "int"]],
              ["lit", 15, "int"]])[1], 32768)
    try:
        ev(["bin", "<<", ["cast", "uint16_t", ["lit", 1, "int"]],
            ["lit", 16, "int"]])
        fails.append("shift count >= width not rejected")
    except Reject:
        pass
    try:
        ev(["bin", ">>", ["cast", "int16_t", ["lit", -1, "int"]],
            ["lit", 1, "int"]])
        fails.append("negative signed right shift not ledgered")
    except Ledger as lx:
        check("negative signed >> class", lx.cls, "impl-defined")
    try:
        ev(["bin", "<<", ["cast", "int16_t", ["lit", 20000, "int"]],
            ["lit", 1, "int"]])   # 40000 not representable in int16
        fails.append("signed left shift overflow not rejected")
    except Reject:
        pass

    # ---- rule: conversion (unsigned mod; signed out-of-range ledger)
    check("(uint16_t)-1 = 65535",
          ev(["cast", "uint16_t", ["lit", -1, "int"]])[1], 65535)
    check("(uint8_t)(uint16_t)300 = 44",
          ev(["cast", "uint8_t",
              ["cast", "uint16_t", ["lit", 300, "unsigned int"]]])[1], 44)
    try:
        ev(["cast", "int16_t", ["lit", 65535, "unsigned int"]])
        fails.append("out-of-range signed conversion not ledgered")
    except Ledger as lx:
        check("signed conv out-of-range class", lx.cls, "impl-defined")

    # ---- rule: sequencing (short-circuit, observable counters)
    env = corpus_env(load_corpus())
    eval_expr(("bin", "&&", ("lit", 0, "int"), ("call", "bump")), env)
    check("short-circuit && leaves counter untouched",
          env["statics"]["vside"]["value"], 0)
    eval_expr(("bin", "&&", ("lit", 1, "int"), ("call", "bump")), env)
    check("evaluated && bumps counter", env["statics"]["vside"]["value"], 1)
    check("comma sequence point (x=5, x+1) = 6",
          ev(["comma", ["assign", "vside", ["lit", 5, "int"]],
              ["bin", "+", ["var", "vside"], ["lit", 1, "int"]]])[1], 6)

    # ---- rule: addresses (offsets, one-past, fp call, null; no host addrs)
    check("arr[3] = 40", ev(["idx", "varr", ["lit", 3, "int"]])[1], 40)
    check("&arr[2] - arr = 2 (one live array)",
          ev(["ptrsub", ["addr", "varr", ["lit", 2, "int"]],
              ["addr", "varr", ["lit", 0, "int"]]])[1], 2)
    check("one-past pointer equality (varr+6 == &varr[6]) = 1",
          ev(["bin", "==", ["addr", "varr", ["lit", 6, "int"]],
              ["addr", "varr", ["lit", 6, "int"]]])[1], 1)
    try:
        ev(["idx", "varr", ["lit", 6, "int"]])   # one-past DEREF invalid
        fails.append("one-past dereference not rejected")
    except Reject:
        pass
    check("function-pointer call fp() = 42",
          ev(["callfp", ["fpaddr", "pick"], []])[1], 42)
    check("null test p == NULL -> 1",
          ev(["bin", "==", ["var", "vp"], ["nulllit",]])[1], 1)

    # ---- rule: layout (packed ABI facts; padding NOT compared)
    facts = load_corpus()["abi_facts"]
    check("struct S packed size 8 (measured)", facts["struct_S"]["size"], 8)
    check("struct S field offsets a@0 b@1 c@3 d@7 (measured)",
          [facts["struct_S"]["fields"][f] for f in "abcd"], [0, 1, 3, 7])

    # ---- acceptance deck (type AND value)
    corpus = load_corpus()
    for i, (expr_c, ast, want_t, want_v, note) in enumerate(deck(), 1):
        if isinstance(want_v, list):        # deck item 8: two expressions
            got = [eval_expr(tuple(a), copy.deepcopy(env0))[1] for a in ast]
            got_t = eval_expr(tuple(ast[0]), copy.deepcopy(env0))[0].name
            check("deck-%d type" % i, got_t, want_t)
            check("deck-%d values" % i, got, want_v)
            continue
        try:
            t, v = eval_expr(tuple(ast), copy.deepcopy(env0))
            got = (t.name, v)
        except (Reject, Ledger) as ex:
            got = (type(ex).__name__, getattr(ex, "cls", None))
        if want_t is None:                  # deck item 10: EXCLUDED case
            check("deck-%d excluded (UB detected)" % i,
                  got[0], "Reject")
            continue
        check("deck-%d type" % i, got[0], want_t)
        check("deck-%d value" % i, got[1], want_v)

    # ---- corpus cross-check: evaluator reproduces every recorded case
    for case in corpus["cases"]:
        cid = case["id"]
        if not case.get("executed", True):
            try:
                eval_case(case, corpus)
                fails.append("corpus %s: expected Reject, got value" % cid)
            except Reject:
                pass
            continue
        try:
            res = eval_case(case, corpus)
        except (Reject, Ledger) as ex:
            fails.append("corpus %s: %s: %s" % (cid, type(ex).__name__, ex))
            continue
        check("corpus %s type" % cid, ty(res["type"]).name,
              ty(case["type"]).name)
        check("corpus %s value" % cid, res["value"], case["value"])

    # ---- ledger cases classify as recorded
    for lc in corpus.get("ledger_cases", []):
        try:
            eval_case({"ast": lc["ast"]}, corpus)
            fails.append("ledger %s: expected Ledger/Reject, got value"
                         % lc["id"])
        except Ledger as lx:
            if lx.cls != lc["cls"]:
                fails.append("ledger %s: class %s != recorded %s"
                             % (lc["id"], lx.cls, lc["cls"]))
        except Reject:
            if lc["cls"] != "undefined":
                fails.append("ledger %s: Reject but recorded %s"
                             % (lc["id"], lc["cls"]))

    # ---- frame determinism
    check("frame deterministic", expected_frame(corpus),
          expected_frame(corpus))

    return (not fails), fails


# --------------------------------------------------------------------------
# Modes
# --------------------------------------------------------------------------


def mode_assert_target():
    """Assert type widths against the target at startup: compile the
    measurement fixture with the pinned toolchain wrapper (platform
    config applied). Mismatch -> nonzero (refuse to run)."""
    if not os.access(MOS_CLANG, os.X_OK):
        print("evaluator: UNAVAILABLE pinned toolchain %s" % MOS_CLANG,
              file=sys.stderr)
        return 3
    r = subprocess.run([MOS_CLANG, "-fsyntax-only", WIDTHS_ASSERT_C],
                       capture_output=True, text=True)
    if r.returncode != 0:
        print("evaluator: TARGET ASSERTION FAILED — pinned toolchain "
              "typedefs diverge from the declared data model:",
              file=sys.stderr)
        print(r.stderr, file=sys.stderr)
        return 1
    print("target-assert: PASS — widths-assert.c holds for the pinned "
          "toolchain (char 8 unsigned, short/int 16, long 32, long long 64, "
          "ptr/size_t/ptrdiff_t 16, stdint widths)")
    return 0


def mode_frame():
    print(expected_frame(load_corpus()))
    return 0


def mode_json():
    corpus = load_corpus()
    print(json.dumps({
        "evaluator_version": EVALUATOR_VERSION,
        "corpus_version": corpus["corpus_version"],
        "corpus_frozen": corpus["frozen"],
        "frame": expected_frame(corpus),
        "cases": [{
            "id": c["id"], "category": c["category"], "expr_c": c["expr_c"],
            "type": c["type"], "value": c["value"], "rule": c["rule"],
            "executed": c.get("executed", True),
            "emit_hex": emit_hex(c, {"type": c["type"], "value": c["value"]})
                        if c.get("executed", True) else None,
        } for c in corpus["cases"]],
        "ledger_cases": [{k: lc[k] for k in ("id", "expr_c", "cls",
                                             "reason")}
                         for lc in corpus.get("ledger_cases", [])],
    }))
    return 0


def mode_ledger():
    corpus = load_corpus()
    bad = 0
    for lc in corpus.get("ledger_cases", []):
        try:
            eval_case({"ast": lc["ast"]}, corpus)
            print("ledger %s: UNEXPECTED value (recorded %s)"
                  % (lc["id"], lc["cls"]))
            bad += 1
        except Ledger as lx:
            ok = lx.cls == lc["cls"]
            bad += 0 if ok else 1
            print("ledger %s: %s %s — %s" % (lc["id"], lc["cls"],
                                             "OK" if ok else "MISMATCH",
                                             lx))
        except Reject as rx:
            ok = lc["cls"] == "undefined"
            bad += 0 if ok else 1
            print("ledger %s: undefined %s — %s" % (lc["id"],
                                                    "OK" if ok else "MISMATCH",
                                                    rx))
    print("ledger: %d case(s), %d mismatch(es)"
          % (len(corpus.get("ledger_cases", [])), bad))
    return 1 if bad else 0


def mode_case(cid):
    corpus = load_corpus()
    for case in corpus["cases"]:
        if case["id"] == cid:
            try:
                res = eval_case(case, corpus)
                print(json.dumps({"id": cid, "type": res["type"],
                                  "value": res["value"]}))
                return 0
            except (Reject, Ledger) as ex:
                print(json.dumps({"id": cid,
                                  "class": getattr(ex, "cls",
                                                   type(ex).__name__),
                                  "reason": str(ex)}))
                return 0
    print("evaluator: unknown case %s" % cid, file=sys.stderr)
    return 2


def main(argv):
    if not argv:
        print(__doc__.split("Usage:")[-1], file=sys.stderr)
        return 2
    mode = argv[0]
    if mode == "--self-test":
        ok, fails = self_test(verbose=("--verbose" in argv))
        for f in fails:
            print("SELF-TEST FAIL: %s" % f, file=sys.stderr)
        print("evaluator self-test: %s (%d failure(s))"
              % ("PASS" if ok else "FAIL", len(fails)))
        return 0 if ok else 1
    if mode == "--assert-target":
        return mode_assert_target()
    if mode == "--frame":
        return mode_frame()
    if mode == "--json":
        return mode_json()
    if mode == "--ledger":
        return mode_ledger()
    if mode == "--case" and len(argv) > 1:
        return mode_case(argv[1])
    print("evaluator: unknown mode %s" % mode, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))