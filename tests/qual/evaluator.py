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
  Type analysis    type_of() +          PURE C type derivation for the
                 cond_common_type()     supported subset — NO execution,
                 (M9-F06 fix)           NO env mutation, fail-closed
                                        Reject for unanalysable
                                        constructs (never guessed)
  Conversion       convert()            unsigned: mod 2^N; signed
                 out-of-range: LEDGER
  Division         div_mod()            truncation toward zero WITHOUT
                 host FP; remainder = a - q*b; zero divisors and
                 unrepresentable signed quotients excluded (Reject)
  Unary !          un "!"               C99 6.5.3.3: 1 iff operand == 0
  (stage-2 fix)                        else 0; None REJECTED (never
                 silently read as 0). Pre-stage-2 this branch was
                 C99-INVERTED — LATENT (zero corpus exercise); fixed
                 here + self-test rule + stage-2 corpus `!` cases
  Shifts           shift_op()           operands promoted SEPARATELY;
                 + M9-F08 fix           RHS evaluated EXACTLY ONCE
                 (single evaluation     (C99 6.5.7; the v2.2 path
                  feeds type + count)   re-evaluated it — impure RHS
                 0 <= count < promoted  fired twice / read a mutated
                 LHS width; invalid     env); 0 <= count < promoted
                 signed left shifts     LHS width; invalid signed
                 excluded; negative     left shifts excluded;
                 signed right shift ->  negative signed right shift
                 LEDGER                 -> LEDGER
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

AST nodes (tuples; corpus JSON carries them as arrays). v1 (M9.2):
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

v2 additions (M9.3 corpus widening; each has a self-test rule check):
  ("cond", c, a, b)                  conditional operator — the
                                     condition is evaluated EXACTLY
                                     ONCE; BOTH operand types are
                                     established by PURE type analysis
                                     (type_of: no execution, no env
                                     mutation); C99 6.5.15 result type
                                     (integer promotions + usual
                                     arithmetic conversions; pointer /
                                     null-pointer subset per the
                                     declared scope); ONLY the selected
                                     branch is executed; its value is
                                     converted to the established common
                                     type. M9-F06 fix: the v2 discipline
                                     EXECUTED pure unselected branches
                                     to establish their type (rejecting
                                     well-defined programs, e.g. an
                                     unselected division by zero) and
                                     ASSUMED compatible branch types
                                     when the unselected branch was
                                     impure (returning the selected
                                     branch's type verbatim — wrong
                                     result type and conversion).
  ("param", name)                    function parameter / loop variable
                                     reference (call/loop scope)
  ("loop", var, start, end, step, body)
                                     bounded counted loop; body runs once
                                     per trip (may assign statics); result
                                     = last body value; 0 trips REJECTED
                                     (out of corpus scope). Fixture uses a
                                     WIDER counter than uint8_t (rule).
  ("switch", scrut, cases)           switch: cases = [[val|null-default,
                                     [stmts]]]; fall-through until
                                     ("break",) or case end; result =
                                     last executed statement value.
  ("break",)                         switch break (statement position)
  ("vararg", i)                      va_arg read i (values supplied pre-
                                     promoted per C99 6.5.2.2 default
                                     argument promotions — rule per case)
  ("structval", layout, {field: v})  struct value (internal repr
                                     ("struct", layout, dict))
  ("sfield", target_ast, field)      field read of a struct value / param
  ("unwrite", union, member, val)    union member write
  ("unread", union, member)          union member read (same-member
                                     round-trips only — cross-member
                                     punning is out of corpus scope)

Pointer values are modelled as ("ptr", array_or_func, index): offsets
within one live array — a host/target ADDRESS is never computed, so no
host address can leak into an expected answer (rule: Addresses).

Corpus schema gate (§3.2): corpus_version "1" (M9.2 frozen) or "2"
(M9.3 widened; records carry "stage"); any other version is REJECTED —
no silent migration.

Usage:
  evaluator.py [--corpus PATH] --self-test   rule self-tests + deck + corpus
  evaluator.py --assert-target  compile widths-assert.c with the pinned
                                toolchain (refuse to run on mismatch)
  evaluator.py [--corpus PATH] --frame       expected target byte stream
  evaluator.py [--corpus PATH] --json        full machine-readable dump
  evaluator.py [--corpus PATH] --ledger      classify the ledger cases
  evaluator.py [--corpus PATH] --case ID     evaluate one corpus case
"""

import copy
import json
import os
import subprocess
import sys

EVALUATOR_VERSION = "2.3"   # 2.3 = M9-F08 shift-RHS evaluated exactly
                            # once (2.2 = M9-F06 cond type/value
                            # separation; 2.1 = stage-2 `!` C99
                            # correction 6.5.3.3)
CORPUS_VERSIONS = ("1", "2")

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
# PURE type analysis (M9-F06 fix) — concerns separated:
#   A. TYPE  : type_of(ast, env)   — no execution, NO env mutation
#   B. VALUE : eval_expr(ast, env) — evaluation + observable effects
#   C. CONV  : to_common()         — selected value -> common type
#   D. EFFECTS: only eval_expr produces them; type_of never does
#   E. REJECT: unsupported constructs are rejected explicitly, never
#              guessed (fail-closed)
# type_of returns a CType for scalar/pointer types and the layout-tag
# STRING for struct values (mirrors eval_expr's struct representation).
# Extension mechanism: add a kind handler below following the existing
# pattern (pure derivation from sub-expression types + env DECLARATIONS
# only); anything unanalysable raises Reject with a named diagnostic —
# a new kind that is not handled is rejected, never silently typed.
# --------------------------------------------------------------------------


def _tkey(t):
    """Structural equality key for a type (CType has no __eq__)."""
    if isinstance(t, str):
        return ("struct", t)
    return (t.name, t.width, t.signed, t.rank)


def _fn_ret_type(env, fname):
    """Return type of a named function (layout tag or CType)."""
    if fname not in env["funcs"]:
        raise Reject("type analysis: unknown function %r" % fname)
    ret = env["funcs"][fname]["ret"]
    return ret if ret.startswith("struct_") else ty(ret)


def _callfp_callee(env, fp_node):
    """Statically resolvable callee of a callfp pointer node.
    Only fpaddr and literal-index reads of a funcptr table are
    resolvable without execution; anything else is REJECTED —
    callee selection from a runtime pointer value is an explicit
    extension point, never guessed."""
    k = fp_node[0]
    if k == "fpaddr":
        return fp_node[1]
    if k == "idx" and len(fp_node) == 3:
        arr_name, idx_node = fp_node[1], fp_node[2]
        arr = env["arrays"].get(arr_name)
        if (arr is not None and arr.get("type") == "funcptr"
                and idx_node[0] == "lit"):
            i = idx_node[1]
            vals = arr["values"]
            if not (0 <= i < len(vals)):
                raise Reject("callfp: table index %r outside funcptr "
                             "table %s" % (i, arr_name))
            return vals[i]
    raise Reject("callfp: callee depends on a runtime pointer value — "
                 "type analysis unsupported (explicit extension point; "
                 "never guessed)")


def type_of(e, env):
    """C99 type of expression e — PURE: never evaluates, never mutates
    env (reads declarations only: static/func/array/abi types, scope
    parameter types). Fail-closed: unsupported constructs raise Reject
    with a named diagnostic (rule: Type analysis / M9-F06)."""
    kind = e[0]

    if kind == "lit":
        return ty(e[2])

    if kind == "var":
        if e[1] not in env["statics"]:
            raise Reject("type analysis: unknown static %r" % e[1])
        return ty(env["statics"][e[1]]["type"])

    if kind == "nulllit":
        return ty("pointer")

    if kind == "cast":
        return ty(e[1])

    if kind == "un":
        op = e[1]
        if op == "!":
            return INT                       # C99 6.5.3.3: int result
        if op in ("-", "~"):
            return promote(type_of(e[2], env))
        raise Reject("type analysis: unknown unary op %r" % op)

    if kind == "assign":
        # C99 6.5.16: assignment-expression type = promoted type of the
        # (converted) left operand — mirrors eval_expr exactly.
        if e[1] not in env["statics"]:
            raise Reject("type analysis: unknown static %r" % e[1])
        return promote(ty(env["statics"][e[1]]["type"]))

    if kind == "comma":
        return type_of(e[2], env)

    if kind == "idx":
        arr = env["arrays"].get(e[1])
        if arr is None:
            raise Reject("type analysis: unknown array %r" % e[1])
        if arr.get("type") == "funcptr":
            return ty("pointer")
        return ty(arr["type"])

    if kind in ("addr", "fpaddr"):
        return ty("pointer")

    if kind == "ptrsub":
        return ty("ptrdiff_t")

    if kind in ("call",):
        return _fn_ret_type(env, e[1])

    if kind == "callfp":
        return _fn_ret_type(env, _callfp_callee(env, e[1]))

    if kind == "abi_sizeof":
        return ty("size_t")

    if kind == "abi_offset":
        return ty("ptrdiff_t")

    if kind == "bin":
        op = e[1]
        if op in LOG_OPS or op in CMP_OPS:
            return INT                       # C99 6.5.8/6.5.9/6.5.12/13/14
        if op in SHIFT_OPS:
            # C99 6.5.7: result type = promoted type of the LHS
            return promote(type_of(e[2], env))
        if op in ARITH_OPS or op in BIT_OPS:
            return usual_arith(type_of(e[2], env), type_of(e[3], env))
        raise Reject("type analysis: unknown binary op %r" % op)

    if kind == "cond":
        return cond_common_type(type_of(e[2], env), type_of(e[3], env))

    if kind == "param":
        return _scope_lookup(env, e[1])[0]   # read-only scope lookup

    if kind == "loop":
        return type_of(e[5], env)            # result = last body value

    if kind == "switch":
        # result = last EXECUTED statement value; the executed statement
        # is not statically known — supported only when every statement
        # of every case carries the SAME type; otherwise REJECT (never
        # guessed). break statements are not expressions.
        types = []
        for case in e[2]:
            for stmt in case[1]:
                if stmt[0] == "break":
                    continue
                types.append(type_of(tuple(stmt), env))
        if not types:
            raise Reject("switch: no executable statement — type "
                         "analysis unsupported")
        if any(_tkey(t) != _tkey(types[0]) for t in types[1:]):
            raise Reject("switch: case statements carry differing "
                         "result types — type analysis unsupported")
        return types[0]

    if kind == "break":
        raise Reject("break is a statement, not an expression — no type")

    if kind == "vararg":
        return ty(e[2]) if len(e) > 2 else INT

    if kind == "structval":
        return e[1]                          # layout tag (struct value)

    if kind == "sref":
        if e[1] not in env["structs"]:
            raise Reject("type analysis: unknown struct static %r" % e[1])
        return env["structs"][e[1]][1]       # layout tag

    if kind == "sfield":
        lt = type_of(e[1], env)
        if not (isinstance(lt, str) and lt.startswith("struct_")):
            raise Reject("sfield on non-struct type %r" % (lt,))
        ftypes = env["abi_facts"].get(lt, {}).get("ftypes", {})
        if e[2] not in ftypes:
            raise Reject("no recorded field type for %s.%s" % (lt, e[2]))
        ftype = ftypes[e[2]]
        return ftype if ftype.startswith("struct_") else ty(ftype)

    if kind in ("unwrite", "unread"):
        return INT                           # corpus union discipline

    raise Reject("type analysis: no rule for AST node kind %r — "
                 "unsupported (fail-closed; extension: add a pure "
                 "handler + self-test)" % (kind,))


def cond_common_type(t1, t2):
    """C99 6.5.15 result type of a conditional expression — from the
    TWO operand types alone (no branch execution):
      - struct layout tags: compatible (same layout) -> that layout;
        differing layouts -> Reject (C99 requires compatible types).
      - pointer operands: declared-subset discipline — pointers are
        modelled uniformly (the evaluator's pointer type carries no
        pointee class to compare); both pointer -> pointer; a null
        pointer constant carries the pointer type. Mixed pointer vs
        integer -> Reject.
      - arithmetic: integer promotions on BOTH operands (6.3.1.1),
        then the usual arithmetic conversions (equal rank with one
        unsigned -> unsigned; rank ladder otherwise). This is the
        discipline the pinned target implements (audit E2: unsigned
        wins, -1 converts to 65535) and standard compilers accept
        even with -pedantic-errors.
    Anything else -> explicit Reject (rule E: never guessed)."""
    if isinstance(t1, str) or isinstance(t2, str):
        if _tkey(t1) == _tkey(t2) and isinstance(t1, str):
            return t1                        # same struct layout
        raise Reject("incompatible conditional operand types: %r vs %r"
                     % (t1, t2))
    if t1.name == "pointer" or t2.name == "pointer":
        if t1.name == "pointer" and t2.name == "pointer":
            return t1                        # pointer/null-pointer subset
        raise Reject("incompatible conditional operand types: pointer "
                     "vs %s" % (t1 if t2.name == "pointer" else t2,))
    return usual_arith(t1, t2)               # promotions inside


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
        v = st["value"]
        if v is None and st.get("bss") and st["type"] != "pointer":
            v = 0            # BSS: zero-initialised static lifetime
        return ty(st["type"]), v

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
            # C99 6.5.3.3: !x is 1 if and only if x == 0, else 0.
            # (M9 corrective stage-2 DISCOVERED DEFECT: this branch was
            # C99-INVERTED — LATENT because no corpus case exercised `!`
            # before stage 2; sweep-oracle.py:84 had its own correct
            # oracle. The fix is load-bearing-verified by the stage-2
            # `!` corpus cases: with the old inversion their expected
            # values would flip and the target matrix would FAIL.)
            # None is resolved DELIBERATELY: rejected, never silently
            # read as 0. For scalar operands None is UNREACHABLE — BSS
            # statics resolve to 0 at var-read, function returns coerce
            # None to 0, union reads are initialised — so the only None
            # source is a nulllit pointer operand, which is outside
            # corpus scope (pointer null tests use ==/!=).
            if v is None:
                raise Reject("unary ! on a null/None value — outside "
                             "corpus scope (pointer null tests use ==/!=)")
            return INT, 1 if v == 0 else 0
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
        if arr.get("type") == "funcptr":
            # function-pointer table element: pointer to named function
            return ty("pointer"), ("ptr", "func:" + arr["values"][idx], 0)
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
        args = [eval_expr(tuple(a), env) for a in (e[2] if len(e) > 2 else [])]
        varargs = e[3] if len(e) > 3 else None
        return _call_body(fn, env, args, varargs)

    if kind == "callfp":
        _, fp = eval_expr(e[1], env)
        if not (isinstance(fp, tuple) and fp[1].startswith("func:")):
            raise Reject("indirect call on non-function-pointer value")
        args = [eval_expr(tuple(a), env) for a in e[2]]
        return _call_body(env["funcs"][fp[1][5:]], env, args)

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
            # C99 6.5.7: the shift RHS is evaluated EXACTLY ONCE — the
            # evaluation above already yielded rt (type) / rv (value).
            # (M9-F08 correction: this path used to RE-EVALUATE the RHS
            # here — an impure RHS fired its effects twice and the second
            # read could see a mutated env. rv is the single evaluation;
            # rt still drives promote(rt).)
            r, _ = _shift(op, lv, rv, promote(lt), promote(rt))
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

    # ---- v2 nodes (M9.3 corpus widening; self-test per rule) ------------

    if kind == "cond":
        # M9-F06 corrected discipline — concerns separated:
        #   A. type:  type_of() on BOTH operands — PURE, no execution
        #   B. value: condition EXACTLY ONCE; ONLY the selected branch
        #   C. conv:  selected value -> established common type
        #   D. effects: only the selected branch can produce them; an
        #      unselected potentially-undefined operation (zero divisor,
        #      invalid shift, ...) is NEVER reached and must NOT be
        #      diagnosed — it is not UB actually executed.
        #   E. unsupported operand constructs: type_of rejects
        #      explicitly (fail-closed; never guessed).
        _, cv = eval_expr(e[1], env)
        common = cond_common_type(type_of(e[2], env), type_of(e[3], env))
        chosen = e[2] if cv not in (0, None) else e[3]
        _t, v = eval_expr(chosen, env)
        if isinstance(common, str):
            return common, v               # struct value: no scalar conv
        if v is None or isinstance(v, tuple):
            return common, v               # null pointer / pointer value
        return common, to_common(v, common)

    if kind == "param":
        return _scope_lookup(env, e[1])

    if kind == "loop":
        _, start = eval_expr(e[2], env)
        _, end = eval_expr(e[3], env)
        _, step = eval_expr(e[4], env)
        if step == 0:
            raise Reject("loop step 0 excluded by rule")
        var = e[1]
        env["scope"].append({"params": {}, "varargs": [],
                             "loopvars": {var: start}})
        last = None
        trips = 0
        i = start
        try:
            while (i < end) if step > 0 else (i > end):
                env["scope"][-1]["loopvars"][var] = i
                last = eval_expr(e[5], env)
                i += step
                trips += 1
        finally:
            env["scope"].pop()
        if trips == 0:
            raise Reject("loop with 0 trips is out of corpus scope")
        return last

    if kind == "switch":
        _, sv = eval_expr(e[1], env)
        start_idx = None
        for ci, case in enumerate(e[2]):
            if case[0] is not None and sv == case[0]:
                start_idx = ci
                break
        if start_idx is None:
            for ci, case in enumerate(e[2]):
                if case[0] is None:
                    start_idx = ci
                    break
        if start_idx is None:
            raise Reject("switch: no matching case and no default")
        last = None
        broke = False
        # C switch: fall-through — execute from the matched case onward
        # through subsequent case bodies until break or the case list end.
        for case in e[2][start_idx:]:
            for stmt in case[1]:
                if stmt[0] == "break":
                    broke = True
                    break
                last = eval_expr(stmt, env)
            if broke:
                break
        if last is None:
            raise Reject("switch: no statement executed (out of scope)")
        return last

    if kind == "break":
        raise Reject("break outside switch statement")

    if kind == "vararg":
        for frame in reversed(env["scope"]):
            if frame.get("varargs") is not None and e[1] < len(frame["varargs"]):
                vt = ty(e[2]) if len(e) > 2 else INT
                return vt, frame["varargs"][e[1]]
        raise Reject("unbound va_arg read %d" % e[1])

    if kind == "structval":
        return e[1], ("struct", e[1], dict(e[2]))

    if kind == "sref":
        if e[1] not in env["structs"]:
            raise Reject("unknown struct static %r" % e[1])
        st = env["structs"][e[1]]        # ("struct", layout, dict)
        return st[1], st                 # (layout tag, struct value)

    if kind == "sfield":
        t, v = eval_expr(e[1], env)
        if not (isinstance(v, tuple) and v and v[0] == "struct"):
            raise Reject("sfield on non-struct value")
        if e[2] not in v[2]:
            raise Reject("no such field %r in struct %s" % (e[2], v[1]))
        facts = env["abi_facts"].get(v[1], {})
        ftypes = facts.get("ftypes", {})
        if e[2] not in ftypes:
            raise Reject("no recorded field type for %s.%s" % (v[1], e[2]))
        ftype = ftypes[e[2]]
        fv = v[2][e[2]]
        if ftype.startswith("struct_"):
            return ftype, ("struct", ftype, dict(fv))
        return ty(ftype), fv

    if kind == "unwrite":
        if e[1] not in env["unions"]:
            raise Reject("unknown union %r" % e[1])
        _, val = eval_expr(e[3], env)
        env["unions"][e[1]][e[2]] = val
        return INT, val

    if kind == "unread":
        if e[1] not in env["unions"]:
            raise Reject("unknown union %r" % e[1])
        if e[2] not in env["unions"][e[1]]:
            raise Reject("no such member %r in union %s" % (e[2], e[1]))
        return INT, env["unions"][e[1]][e[2]]

    raise Reject("unknown AST node %r" % (e,))


def _call_body(fn, env, args=(), varargs=None):
    """Direct/indirect call: bind parameters (copies — by-value ABI),
    evaluate the body with side effects persisting in env (statics are
    shared — sequencing model). Recursion: the scope stack bounds depth;
    the generator keeps corpus recursion depth small (defined depth)."""
    params = fn.get("params", [])
    if len(args) != len(params):
        raise Reject("call %s: %d argument(s) for %d parameter(s)"
                     % (fn.get("name", "?"), len(args), len(params)))
    frame = {"params": {}, "varargs": list(varargs) if varargs else []}
    for (pname, ptype), (_pt, pv) in zip(params, args):
        pt = ptype if ptype.startswith("struct_") else ty(ptype)
        frame["params"][pname] = (pt, _copy_value(pv))
    env["scope"].append(frame)
    try:
        t, v = eval_expr(fn["body"], env)
    finally:
        env["scope"].pop()
    if fn["ret"].startswith("struct_"):
        return fn["ret"], v        # internal struct repr — not emittable
    return ty(fn["ret"]), v if v is not None else 0


def _copy_value(v):
    """By-value copy of a parameter (struct dicts copy; scalars don't)."""
    if isinstance(v, tuple) and v and v[0] == "struct":
        return (v[0], v[1], dict(v[2]))
    return v


def _scope_lookup(env, name):
    for frame in reversed(env["scope"]):
        if name in frame["params"]:
            return frame["params"][name]
        if name in frame.get("loopvars", {}):
            return INT, frame["loopvars"][name]
    raise Reject("unbound parameter/loop variable %r" % name)


# --------------------------------------------------------------------------
# Corpus handling
# --------------------------------------------------------------------------


def _gate_corpus(corpus):
    """Schema-version gate (§3.2): known versions only; v2 records must
    carry 'stage'. Returns the (possibly normalised) corpus or raises."""
    ver = corpus.get("corpus_version")
    if ver not in CORPUS_VERSIONS:
        raise ValueError("corpus schema version %r unsupported (known: %s) "
                         "— §3.2: reject unrecognised versions" %
                         (ver, ", ".join(CORPUS_VERSIONS)))
    if ver == "2":
        for case in corpus["cases"]:
            if "stage" not in case:
                raise ValueError("corpus v2 record %r missing 'stage'"
                                 % case.get("id"))
    return corpus


def load_corpus(path=CORPUS_PATH):
    with open(path) as fh:
        return _gate_corpus(json.load(fh))


def corpus_env(corpus):
    return {
        "statics": {k: (dict(v, value=0) if v.get("bss") and
                        v["value"] is None and v["type"] != "pointer"
                        else dict(v))
                    for k, v in corpus["statics"].items()},
        "arrays": {k: dict(v, values=list(v["values"]))
                   for k, v in corpus["arrays"].items()},
        "funcs": corpus["funcs"],
        "abi_facts": corpus["abi_facts"],
        "unions": {k: dict(v) for k, v in corpus.get("unions", {}).items()},
        "structs": {k: ("struct", v["layout"], dict(v["values"]))
                    for k, v in corpus.get("structs", {}).items()},
        "scope": [],          # call/loop scope stack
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
    if isinstance(v, tuple) and v and v[0] == "struct":
        raise Reject("struct value has no emitted scalar form")
    return {"type": t.name if hasattr(t, "name") else str(t), "value": v}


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


def self_test(verbose=False, corpus_path=CORPUS_PATH):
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

    env0 = corpus_env(load_corpus(corpus_path))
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
    env = corpus_env(load_corpus(corpus_path))
    eval_expr(("bin", "&&", ("lit", 0, "int"), ("call", "bump")), env)
    check("short-circuit && leaves counter untouched",
          env["statics"]["vside"]["value"], 0)
    eval_expr(("bin", "&&", ("lit", 1, "int"), ("call", "bump")), env)
    check("evaluated && bumps counter", env["statics"]["vside"]["value"], 1)
    check("comma sequence point (x=5, x+1) = 6",
          ev(["comma", ["assign", "vside", ["lit", 5, "int"]],
              ["bin", "+", ["var", "vside"], ["lit", 1, "int"]]])[1], 6)

    # ---- rule: unary ! (C99 6.5.3.3; stage-2 DISCOVERED DEFECT) -----
    # The pre-fix evaluator was C99-INVERTED (`!x` returned 1 iff x was
    # NONzero). It stayed LATENT because zero corpus cases exercised `!`
    # before stage 2 — this self-test rule is the gap that let it
    # survive; the stage-2 corpus `!` cases verify the fix on the target
    # matrix as well (a `!` case under the old inversion flips the
    # expected value -> matrix FAIL).
    check("!0 == 1 (C99 6.5.3.3)",
          ev(["un", "!", ["lit", 0, "int"]])[1], 1)
    check("!5 == 0 (nonzero -> 0)",
          ev(["un", "!", ["lit", 5, "int"]])[1], 0)
    check("!-1 == 0 (negative nonzero -> 0)",
          ev(["un", "!", ["un", "-", ["lit", 1, "int"]]])[1], 0)
    check("!(uint16_t)0xFFFF == 0 (promoted unsigned int nonzero)",
          ev(["un", "!", ["cast", "uint16_t",
                          ["lit", 65535, "int"]]])[1], 0)
    try:
        ev(["un", "!", ["nulllit"]])
        fails.append("! on nulllit not rejected (None must never silently "
                     "read as 0)")
    except Reject:
        pass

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
    facts = load_corpus(corpus_path)["abi_facts"]
    check("struct S packed size 8 (measured)", facts["struct_S"]["size"], 8)
    check("struct S field offsets a@0 b@1 c@3 d@7 (measured)",
          [facts["struct_S"]["fields"][f] for f in "abcd"], [0, 1, 3, 7])

    # ---- acceptance deck (type AND value)
    corpus = load_corpus(corpus_path)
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
            # Exclusion-validation (S5 precedent; M9.3a-ii excl_class):
            # the recorded class is asserted — Reject or Ledger(cls).
            cls = case.get("excl_class", "Reject")
            try:
                eval_case(case, corpus)
                fails.append("corpus %s: expected %s, got value"
                             % (cid, cls))
            except Reject:
                if cls != "Reject":
                    fails.append("corpus %s: Reject but recorded %s"
                                 % (cid, cls))
            except Ledger as lx:
                if cls != "impl-defined" or lx.cls != "impl-defined":
                    fails.append("corpus %s: Ledger(%s) but recorded %s"
                                 % (cid, lx.cls, cls))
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

    # ---- schema-version gate (§3.2): unknown versions rejected
    try:
        _gate_corpus({"corpus_version": "3", "cases": []})
        fails.append("corpus version gate: '3' not rejected")
    except ValueError:
        pass
    try:
        _gate_corpus({"corpus_version": "2", "cases": [{"id": "X"}]})
        fails.append("corpus version gate: v2 record without stage not rejected")
    except ValueError:
        pass

    # ---- v2 rules (M9.3 corpus widening): one check per new rule -------
    t2 = {
        "statics": {"obs": {"type": "uint16_t", "value": 0},
                    "swr": {"type": "uint16_t", "value": 0},
                    "bss1": {"type": "uint16_t", "value": None, "bss": True},
                    "wp": {"type": "pointer", "value": None, "bss": True}},
        "arrays": {"fptab": {"type": "funcptr", "values": ["f1", "f2"]},
                   "m2": {"type": "uint16_t",
                          "values": [10, 20, 30, 40, 50, 60]}},
        "funcs": {
            "f1": {"ret": "uint16_t", "body": ["lit", 11, "int"]},
            "f2": {"ret": "uint16_t", "body": ["lit", 22, "int"]},
            "fact": {"ret": "long", "params": [["n", "int"]],
                     "body": ["cond",
                              ["bin", "<=", ["param", "n"], ["lit", 1, "int"]],
                              ["lit", 1, "int"],
                              ["bin", "*", ["param", "n"],
                               ["call", "fact",
                                [["bin", "-", ["param", "n"],
                                  ["lit", 1, "int"]]]]]]},
            "varsum": {"ret": "int", "params": [["a", "int"]],
                       "body": ["bin", "+", ["param", "a"],
                                ["bin", "+", ["vararg", 0], ["vararg", 1]]]},
            "byvalp": {"ret": "uint16_t", "params": [["p", "struct_P"]],
                       "body": ["bin", "+",
                                ["sfield", ["param", "p"], "a"],
                                ["sfield", ["param", "p"], "b"]]},
            "retP": {"ret": "struct_P",
                     "body": ["structval", "struct_P",
                              {"a": 9, "b": 100}]},
            "iseven": {"ret": "int", "params": [["n", "int"]],
                       "body": ["cond",
                                ["bin", "==", ["param", "n"],
                                 ["lit", 0, "int"]],
                                ["lit", 1, "int"],
                                ["call", "isodd",
                                 [["bin", "-", ["param", "n"],
                                   ["lit", 1, "int"]]]]]},
            "isodd": {"ret": "int", "params": [["n", "int"]],
                      "body": ["cond",
                               ["bin", "==", ["param", "n"],
                                ["lit", 0, "int"]],
                               ["lit", 0, "int"],
                               ["call", "iseven",
                                [["bin", "-", ["param", "n"],
                                  ["lit", 1, "int"]]]]]},
            "vu": {"ret": "unsigned int", "params": [["a", "int"]],
                   "body": ["cast", "unsigned int",
                            ["bin", "+", ["param", "a"],
                             ["vararg", 0, "unsigned int"]]]},
        },
        "abi_facts": {"struct_P": {"size": 3, "fields": {"a": 0, "b": 1},
                                   "ftypes": {"a": "uint8_t",
                                              "b": "uint16_t"}}},
        "unions": {"U1": {"u": 0}},
        "structs": {"sp": ("struct", "struct_P", {"a": 1, "b": 515})},
        "scope": [],
    }
    ev2 = lambda e: eval_expr(tuple(e), copy.deepcopy(t2))  # noqa: E731

    check("v2 cond: selected branch value",
          ev2(["cond", ["lit", 0, "int"],
               ["assign", "obs", ["lit", 5, "int"]],
               ["lit", 7, "int"]])[1], 7)
    envc = copy.deepcopy(t2)
    eval_expr(("cond", ("lit", 0, "int"),
               ("assign", "obs", ("lit", 5, "int")),
               ("lit", 7, "int")), envc)
    check("v2 cond: impure unselected branch NOT evaluated",
          envc["statics"]["obs"]["value"], 0)
    check("v2 cond: mixed PURE branches -> usual_arith common type",
          [ev2(["cond", ["lit", 0, "int"],
                ["lit", 300, "unsigned int"],
                ["lit", 7, "int"]])[0].name,
           ev2(["cond", ["lit", 0, "int"],
                ["lit", 300, "unsigned int"],
                ["lit", 7, "int"]])[1]],
          ["unsigned int", 7])
    check("v2 loop: counted loop accumulates via assign (0..4 -> 10)",
          ev2(["loop", "i", ["lit", 0, "int"], ["lit", 5, "int"],
               ["lit", 1, "int"],
               ["assign", "obs",
                ["bin", "+", ["var", "obs"], ["param", "i"]]]])[1], 10)
    try:
        ev2(["loop", "i", ["lit", 5, "int"], ["lit", 5, "int"],
             ["lit", 1, "int"], ["lit", 1, "int"]])
        fails.append("v2 loop: 0-trip loop not rejected")
    except Reject:
        pass
    check("v2 switch: fall-through 1->2 accumulate + break = 11",
          ev2(["switch", ["lit", 1, "int"],
               [[1, [["assign", "swr", ["lit", 10, "int"]]]],
                [2, [["assign", "swr",
                      ["bin", "+", ["var", "swr"], ["lit", 1, "int"]]],
                     ["break"]]],
                [None, [["assign", "swr", ["lit", 99, "int"]]]]]])[1], 11)
    check("v2 switch: default case on no match = 99",
          ev2(["switch", ["lit", 9, "int"],
               [[1, [["assign", "swr", ["lit", 10, "int"]]]],
                [None, [["assign", "swr", ["lit", 99, "int"]]]]]])[1], 99)
    check("v2 param/recursion: fact(5) = 120 (long)",
          [ev2(["call", "fact", [["lit", 5, "int"]]])[0].name,
           ev2(["call", "fact", [["lit", 5, "int"]]])[1]],
          ["long", 120])
    check("v2 mutual recursion: is_even(4) = 1",
          ev2(["call", "iseven", [["lit", 4, "int"]]])[1], 1)
    check("v2 vararg: varsum(40, 2, 2) = 44 (default promotions)",
          ev2(["call", "varsum", [["lit", 40, "int"]], [2, 2]])[1], 44)
    check("v2 struct by-value param: byvalp({a:1,b:515}) = 516",
          ev2(["call", "byvalp",
               [["structval", "struct_P", {"a": 1, "b": 515}]]])[1], 516)
    check("v2 struct by-value return: sfield(retP(), b) = 100",
          ev2(["sfield", ["call", "retP"], "b"])[1], 100)
    check("v2 funcptr table: callfp fptab[1] = 22",
          ev2(["callfp", ["idx", "fptab", ["lit", 1, "int"]], []])[1], 22)
    check("v2 union round-trip: unwrite/unread U1.u = 0x4142",
          ev2(["unwrite", "U1", "u", ["lit", 0x4142, "unsigned int"]])[1],
          0x4142)
    check("v2 BSS static reads 0", ev2(["var", "bss1"])[1], 0)
    check("v2 enum constants: int-literal arithmetic (enum compatible with "
          "int on target)",
          ev2(["bin", "+", ["lit", 7, "int"], ["lit", 300, "int"]])[1], 307)
    check("v2 sref/sfield nested: sp.b = 515",
          ev2(["sfield", ["sref", "sp"], "b"])[1], 515)
    check("v2 typed vararg: vu(0, 65535) = 65535 (unsigned int read)",
          ev2(["call", "vu", [["lit", 0, "int"]], [65535]])[1], 65535)
    check("v2 pointer BSS reads NULL (None)",
          ev2(["var", "wp"])[1], None)

    # ---- rule: cond type/value separation (M9-F06 correction) ------
    # The v2 discipline EXECUTED pure unselected branches to establish
    # their type and ASSUMED compatible types for impure ones. Both are
    # wrong: the unselected branch must never execute (well-defined
    # programs must not be rejected), and the result type comes from
    # PURE type analysis of BOTH operands (C99 6.5.15 + promotions +
    # usual arithmetic conversions). Every check below asserts TYPE and
    # VALUE independently + final env state (side-effect counts).
    t3 = {
        "statics": {"c": {"type": "int", "value": 1},
                    "c0": {"type": "int", "value": 0},
                    "zero": {"type": "int", "value": 0},
                    "x": {"type": "uint8_t", "value": 255},
                    "y": {"type": "uint8_t", "value": 0},
                    "u": {"type": "unsigned int", "value": 0},
                    "s8": {"type": "int8_t", "value": -1},
                    "u16": {"type": "uint16_t", "value": 65535},
                    "i32": {"type": "int32_t", "value": 70000},
                    "vp": {"type": "pointer", "value": None},
                    "cnt": {"type": "int", "value": 0}},
        "arrays": {"varr": {"type": "uint16_t",
                            "values": [10, 20, 30, 40, 50, 60]}},
        "funcs": {"bump": {"ret": "int",
                           "body": ["assign", "cnt",
                                    ["bin", "+", ["var", "cnt"],
                                     ["lit", 1, "int"]]]}},
        "abi_facts": {}, "unions": {}, "structs": {}, "scope": [],
    }
    ev3 = lambda e: eval_expr(tuple(e), copy.deepcopy(t3))  # noqa: E731

    def ev3_state(e, name):
        envc = copy.deepcopy(t3)
        eval_expr(tuple(e), envc)
        return envc["statics"][name]["value"]

    # E1 shape: sizeof context — promoted int (2 bytes), NOT uint8_t
    e1 = ["cond", ["var", "c"], ["var", "x"],
          ["assign", "y", ["lit", 1, "int"]]]
    check("F06-E1 type int (promoted, both branches)",
          ev3(e1)[0].name, "int")
    check("F06-E1 sizeof bytes = 2", ev3(e1)[0].width // 8, 2)
    check("F06-E1 value 255 (selected x)", ev3(e1)[1], 255)
    check("F06-E1 unselected assign NOT executed (y==0)",
          ev3_state(e1, "y"), 0)
    check("F06-E1 false condition selects assign (value 1)",
          ev3(["cond", ["var", "c0"], ["var", "x"],
               ["assign", "y", ["lit", 1, "int"]]])[1], 1)
    check("F06-E1 false condition: selected assign executed (y==1)",
          ev3_state(["cond", ["var", "c0"], ["var", "x"],
                     ["assign", "y", ["lit", 1, "int"]]], "y"), 1)
    # E2 shape: unsigned wins; -1 converts to 65535; comparison -> 0
    e2c = ["cond", ["var", "c"], ["un", "-", ["lit", 1, "int"]],
           ["assign", "u", ["lit", 1, "unsigned int"]]]
    check("F06-E2 cond type unsigned int", ev3(e2c)[0].name,
          "unsigned int")
    check("F06-E2 cond value 65535 (converted -1)", ev3(e2c)[1], 65535)
    check("F06-E2 unselected assign NOT executed (u==0)",
          ev3_state(e2c, "u"), 0)
    check("F06-E2 (cond) < 0 == 0",
          ev3(["bin", "<", e2c, ["lit", 0, "int"]])[1], 0)
    # E3 shape: unselected division/remainder by zero never reached
    check("F06-E3 type int", ev3(["cond", ["var", "c"],
          ["lit", 7, "int"],
          ["bin", "/", ["lit", 1, "int"], ["var", "zero"]]])[0].name,
          "int")
    check("F06-E3 value 7 (unselected div-by-zero NOT evaluated)",
          ev3(["cond", ["var", "c"], ["lit", 7, "int"],
               ["bin", "/", ["lit", 1, "int"], ["var", "zero"]]])[1],
          7)
    check("F06 unselected remainder-by-zero NOT evaluated",
          ev3(["cond", ["var", "c"], ["lit", 5, "int"],
               ["bin", "%", ["lit", 7, "int"], ["var", "zero"]]])[1],
          5)
    # nested conditionals
    check("F06 nested cond: type+value",
          [ev3(["cond", ["var", "c"],
               ["cond", ["var", "c0"], ["lit", 1, "int"],
                ["lit", 2, "unsigned int"]],
               ["lit", 3, "unsigned int"]])[0].name,
           ev3(["cond", ["var", "c"],
                ["cond", ["var", "c0"], ["lit", 1, "int"],
                 ["lit", 2, "unsigned int"]],
                ["lit", 3, "unsigned int"]])[1]],
          ["unsigned int", 2])
    # signed/unsigned equal rank + different rank
    check("F06 equal rank s/u: unsigned wins",
          [ev3(["cond", ["var", "c"], ["lit", -1, "int"],
                ["lit", 1, "unsigned int"]])[0].name,
           ev3(["cond", ["var", "c"], ["lit", -1, "int"],
                ["lit", 1, "unsigned int"]])[1]],
          ["unsigned int", 65535])
    check("F06 equal rank false condition: selected value",
          ev3(["cond", ["var", "c0"], ["lit", -1, "int"],
               ["lit", 1, "unsigned int"]])[1], 1)
    check("F06 unequal rank long vs uint16: long wins",
          [ev3(["cond", ["var", "c"], ["var", "i32"],
                ["cast", "uint16_t", ["lit", 65535, "unsigned int"]]])
           [0].name,
           ev3(["cond", ["var", "c"], ["var", "i32"],
                ["cast", "uint16_t", ["lit", 65535, "unsigned int"]]])
           [1]],
          ["long", 70000])
    # uint8_t / int8_t promotions (declaration width would give u8/s8)
    check("F06 u8 vs s8: both promote to int",
          [ev3(["cond", ["var", "c"], ["var", "x"], ["var", "s8"]])
           [0].name,
           ev3(["cond", ["var", "c"], ["var", "x"], ["var", "s8"]])[1]],
          ["int", 255])
    # uint16_t vs signed int (equal rank, unsigned wins)
    check("F06 u16 vs int: unsigned int",
          [ev3(["cond", ["var", "c"], ["var", "u16"],
                ["lit", 1, "int"]])[0].name,
           ev3(["cond", ["var", "c"], ["var", "u16"],
                ["lit", 1, "int"]])[1]],
          ["unsigned int", 65535])
    # 32-bit arithmetic through cond
    check("F06 32-bit: long + long -> long",
          [ev3(["cond", ["var", "c"], ["var", "i32"],
                ["cast", "int32_t", ["lit", -5, "int"]]])[0].name,
           ev3(["cond", ["var", "c"], ["var", "i32"],
                ["cast", "int32_t", ["lit", -5, "int"]]])[1]],
          ["long", 70000])
    # selected assignment expression: executed + promoted type
    check("F06 selected assign: value + side effect",
          [ev3(["cond", ["var", "c"], ["assign", "y",
                                    ["lit", 9, "int"]],
                ["lit", 0, "int"]])[1],
           ev3_state(["cond", ["var", "c"],
                      ["assign", "y", ["lit", 9, "int"]],
                      ["lit", 0, "int"]], "y")],
          [9, 9])
    # unselected invalid runtime shift count
    check("F06 unselected invalid shift NOT evaluated",
          ev3(["cond", ["var", "c"], ["lit", 7, "int"],
               ["bin", "<<", ["cast", "uint16_t",
                             ["lit", 1, "unsigned int"]],
                ["lit", 16, "int"]]])[1], 7)
    # calls with observable effects: unselected skipped, selected runs
    check("F06 unselected call: cnt untouched",
          [ev3(["cond", ["var", "c"], ["lit", 5, "int"],
                ["call", "bump", []]])[1],
           ev3_state(["cond", ["var", "c"], ["lit", 5, "int"],
                      ["call", "bump", []]], "cnt")],
          [5, 0])
    check("F06 selected call: cnt bumped",
          ev3_state(["cond", ["var", "c0"], ["lit", 5, "int"],
                     ["call", "bump", []]], "cnt"), 1)
    # nested logical AND/OR inside branches keep short-circuit effects
    check("F06 && short-circuit inside selected branch: cnt 0",
          [ev3(["cond", ["var", "c"],
                ["bin", "&&", ["lit", 0, "int"], ["call", "bump", []]],
                ["lit", 2, "int"]])[1],
           ev3_state(["cond", ["var", "c"],
                      ["bin", "&&", ["lit", 0, "int"],
                       ["call", "bump", []]],
                      ["lit", 2, "int"]], "cnt")],
          [0, 0])
    check("F06 && nonzero left inside selected branch: bump runs, value 1",
          [ev3(["cond", ["var", "c"],
                ["bin", "&&", ["lit", 1, "int"], ["call", "bump", []]],
                ["lit", 2, "int"]])[1],
           ev3_state(["cond", ["var", "c"],
                      ["bin", "&&", ["lit", 1, "int"],
                       ["call", "bump", []]],
                      ["lit", 2, "int"]], "cnt")],
          [1, 1])
    check("F06 || short-circuit inside selected branch: cnt 0",
          ev3_state(["cond", ["var", "c0"], ["call", "bump", []],
                     ["bin", "||", ["lit", 1, "int"],
                      ["call", "bump", []]]], "cnt"), 0)
    # unary ! inside cond (stage-2 fix must stay effective)
    check("F06 !0 inside cond = 1, unselected assign skipped",
          [ev3(["cond", ["var", "c"], ["un", "!", ["lit", 0, "int"]],
                ["assign", "y", ["lit", 1, "int"]]])[1],
           ev3_state(["cond", ["var", "c"],
                      ["un", "!", ["lit", 0, "int"]],
                      ["assign", "y", ["lit", 1, "int"]]], "y")],
          [1, 0])
    # conditional inside a comparison
    check("F06 cond == 255 -> 1",
          ev3(["bin", "==", ["cond", ["var", "c"], ["var", "x"],
                            ["lit", 0, "int"]],
               ["lit", 255, "int"]])[1], 1)
    # compatible pointer operands + null pointer (declared subset)
    check("F06 pointer vs null: selected ptr",
          ev3(["cond", ["var", "c"], ["addr", "varr",
                                      ["lit", 2, "int"]],
               ["nulllit",]])[1], ("ptr", "varr", 2))
    check("F06 pointer vs null: selected null -> None",
          ev3(["cond", ["var", "c0"], ["addr", "varr",
                                       ["lit", 0, "int"]],
                ["nulllit",]])[1], None)
    check("F06 pointer result type", ev3(["cond", ["var", "c"],
          ["addr", "varr", ["lit", 1, "int"]],
          ["addr", "varr", ["lit", 4, "int"]]])[0].name, "pointer")
    # incompatible operands -> explicit Reject (never guessed)
    for nm, bad in [
            ("pointer vs int", ["cond", ["var", "c"],
                                ["lit", 1, "int"],
                                ["addr", "varr", ["lit", 0, "int"]]]),
            ("struct vs int", ["cond", ["var", "c"],
                               ["structval", "struct_P", {"a": 1}],
                               ["lit", 1, "int"]]),
            ("runtime-callee callfp", ["cond", ["var", "c"],
                                       ["callfp", ["var", "vp"], []],
                                       ["lit", 1, "int"]]),
    ]:
        try:
            ev3(bad)
            fails.append("F06 incompatible %s not rejected" % nm)
        except Reject:
            pass
    # type analysis alone does NOT mutate the evaluation environment
    env3n = copy.deepcopy(t3)
    snap = json.dumps(env3n, sort_keys=True)
    type_of(["assign", "y", ["lit", 5, "int"]], env3n)
    type_of(["call", "bump", []], env3n)
    type_of(e1, env3n)
    type_of(e2c, env3n)
    check("type_of does not mutate env", json.dumps(env3n,
          sort_keys=True), snap)
    check("type_of returns promoted type without executing",
          type_of(e1, env3n).name, "int")
    # separation proof: type_of succeeds while eval_expr is a RAISER
    def _eval_raiser(e, env):
        raise AssertionError("eval_expr called during type analysis")

    saved_eval = globals()["eval_expr"]
    globals()["eval_expr"] = _eval_raiser
    try:
        t_iso = type_of(e1, copy.deepcopy(t3))
        check("type_of never evaluates (eval_expr stubbed to raise)",
              t_iso.name, "int")
    finally:
        globals()["eval_expr"] = saved_eval
    # unsupported constructs -> explicit rejection (fail-closed)
    for nm, bad, want in [
            ("break", ["break",], "break is a statement"),
            ("unknown node", ["bogus",], "no rule for AST node kind"),
    ]:
        try:
            type_of(bad, copy.deepcopy(t3))
            fails.append("type_of %s not rejected" % nm)
        except Reject as rx:
            if want not in str(rx):
                fails.append("type_of %s: wrong diagnostic %r" % (nm, rx))

    # ---- rule: shift RHS evaluated EXACTLY ONCE (M9-F08 correction) --
    # C99 6.5.7: a shift's right operand is evaluated exactly once. The
    # v2.2 bin branch evaluated it TWICE (type/value pass + shift-count
    # pass) — an impure RHS fired its side effects twice and the second
    # read could see a mutated env (wrong count). Every check below
    # asserts VALUE and the final side-effect counter independently.
    t4 = {
        "statics": {"ia": {"type": "int", "value": 0},
                    "cnt": {"type": "int", "value": 0}},
        "arrays": {},
        "funcs": {"bump": {"ret": "int",
                           "body": ["assign", "cnt",
                                    ["bin", "+", ["var", "cnt"],
                                     ["lit", 1, "int"]]]}},
        "abi_facts": {}, "unions": {}, "structs": {}, "scope": [],
    }
    ev4 = lambda e: eval_expr(tuple(e), copy.deepcopy(t4))  # noqa: E731

    def ev4_state(e, name):
        envc = copy.deepcopy(t4)
        eval_expr(tuple(e), envc)
        return envc["statics"][name]["value"]

    inc_ia = ["assign", "ia",
              ["bin", "+", ["var", "ia"], ["lit", 1, "int"]]]
    # QA probe: 1 << (ia+=1, 2) — C: effect ONCE (ia==1), count 2, 4
    p1 = ["bin", "<<", ["lit", 1, "int"],
          ["comma", inc_ia, ["lit", 2, "int"]]]
    check("F08 impure shift RHS side effect fires ONCE (ia==1)",
          ev4_state(p1, "ia"), 1)
    check("F08 impure shift RHS value 4 (count 2)", ev4(p1)[1], 4)
    # count read AFTER the mutation, once: C: ia==1, count 1, result 2
    p2 = ["bin", "<<", ["lit", 1, "int"],
          ["comma", inc_ia, ["var", "ia"]]]
    check("F08 mutated-env count read once (ia==1)",
          ev4_state(p2, "ia"), 1)
    check("F08 mutated-env count used once (value 2, not 4)",
          ev4(p2)[1], 2)
    # call RHS: C: cnt==1, count 1, 2 << 1 = 4
    p3 = ["bin", "<<", ["lit", 2, "int"], ["call", "bump", []]]
    check("F08 impure call RHS side effect fires ONCE (cnt==1)",
          ev4_state(p3, "cnt"), 1)
    check("F08 impure call RHS value 4 (count 1)", ev4(p3)[1], 4)
    # >> variant: C: ia==1, 16 >> 3 = 2
    p4 = ["bin", ">>", ["lit", 16, "int"],
          ["comma", inc_ia, ["lit", 3, "int"]]]
    check("F08 impure >> RHS fires ONCE (ia==1)",
          ev4_state(p4, "ia"), 1)
    check("F08 impure >> RHS value 2", ev4(p4)[1], 2)
    # pure RHS unchanged (the fix changes nothing it shouldn't)
    check("F08 pure RHS boundary: 1 << 3 = 8 (int)",
          [ev4(["bin", "<<", ["lit", 1, "int"],
                ["lit", 3, "int"]])[0].name,
           ev4(["bin", "<<", ["lit", 1, "int"],
                ["lit", 3, "int"]])[1]],
          ["int", 8])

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


def mode_frame(corpus_path=CORPUS_PATH):
    print(expected_frame(load_corpus(corpus_path)))
    return 0


def mode_json(corpus_path=CORPUS_PATH):
    corpus = load_corpus(corpus_path)
    print(json.dumps({
        "evaluator_version": EVALUATOR_VERSION,
        "corpus_version": corpus["corpus_version"],
        "corpus_frozen": corpus["frozen"],
        "frame": expected_frame(corpus),
        "cases": [{
            "id": c["id"], "category": c["category"], "expr_c": c["expr_c"],
            "type": c["type"], "value": c["value"], "rule": c["rule"],
            "executed": c.get("executed", True),
            "stage": c.get("stage"),
            "emit_hex": emit_hex(c, {"type": c["type"], "value": c["value"]})
                        if c.get("executed", True) else None,
        } for c in corpus["cases"]],
        "ledger_cases": [{k: lc[k] for k in ("id", "expr_c", "cls",
                                             "reason")}
                         for lc in corpus.get("ledger_cases", [])],
    }))
    return 0


def mode_ledger(corpus_path=CORPUS_PATH):
    corpus = load_corpus(corpus_path)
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


def mode_case(cid, corpus_path=CORPUS_PATH):
    corpus = load_corpus(corpus_path)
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


def _main(argv):
    corpus_path = CORPUS_PATH
    args = []
    i = 0
    while i < len(argv):
        if argv[i] == "--corpus":
            if i + 1 >= len(argv):
                print("evaluator: --corpus needs a path", file=sys.stderr)
                return 2
            corpus_path = argv[i + 1]
            i += 2
            continue
        args.append(argv[i])
        i += 1
    argv = args
    if not argv:
        print(__doc__.split("Usage:")[-1], file=sys.stderr)
        return 2
    mode = argv[0]
    if mode == "--self-test":
        ok, fails = self_test(verbose=("--verbose" in argv),
                              corpus_path=corpus_path)
        for f in fails:
            print("SELF-TEST FAIL: %s" % f, file=sys.stderr)
        print("evaluator self-test: %s (%d failure(s))"
              % ("PASS" if ok else "FAIL", len(fails)))
        return 0 if ok else 1
    if mode == "--assert-target":
        return mode_assert_target()
    if mode == "--frame":
        return mode_frame(corpus_path)
    if mode == "--json":
        return mode_json(corpus_path)
    if mode == "--ledger":
        return mode_ledger(corpus_path)
    if mode == "--case" and len(argv) > 1:
        return mode_case(argv[1], corpus_path)
    print("evaluator: unknown mode %s" % mode, file=sys.stderr)
    return 2


def main(argv):
    """D3 (M9.3a-ii QA hygiene): gate rejections and oracle exceptions
    surface as clean PRE-DECLARED diagnostics (§3.1 style) — never raw
    Python tracebacks. Exit 1 on rejection (runners treat any non-zero
    as a failed gate)."""
    try:
        return _main(argv)
    except ValueError as ex:        # corpus version gate / JSON decode
        print("EVAL-DIAG: GATE-REJECT: %s" % ex, file=sys.stderr)
        return 1
    except OSError as ex:           # corpus file missing/unreadable
        print("EVAL-DIAG: CORPUS-IO: %s" % ex, file=sys.stderr)
        return 1
    except Reject as rx:            # oracle exception escaped a mode
        print("EVAL-DIAG: REJECT: %s" % rx, file=sys.stderr)
        return 1
    except Ledger as lx:            # oracle exception escaped a mode
        print("EVAL-DIAG: LEDGER(%s): %s" % (lx.cls, lx), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))