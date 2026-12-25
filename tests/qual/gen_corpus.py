#!/usr/bin/env python3
"""BeebCC M9.3a — deterministic corpus widening generator (30 -> 150 -> 600).

CONTRACT (BEEBCC-Development-Plan.md §5 M9.3):
  "Freeze the initial 30 cases before widening to 150, 600 and finally
  2,400. Reuse existing coverage with stable IDs. Count a case once
  regardless of flags or platforms." The category table (lines 293-310)
  guides coverage; mandatory boundaries per category. Target counts are
  PROPOSALS, not pass claims.

Design:
  * The frozen 30 records (corpus30.json v1) are embedded VERBATIM with
    stable IDs (R1..L3); their fixture statements are hand-declared in
    FROZEN_STMTS (L3's bitfield writes) — the M9.2 fixture is never
    re-derived.
  * New records carry a "stage" field ("150" subset flag + always in
    "600"); corpus_version "2"; the evaluator's version gate rejects
    unknown versions (§3.2).
  * ONE source per case: the typed AST. expr_c is printed from the AST
    (fully parenthesised — precedence-safe) and the fixture C is emitted
    from the SAME AST, so AST<->C-text divergence is structurally
    excluded. Expected type/value are computed by tests/qual/evaluator.py
    at generation time; an unexpected Reject/Ledger is a HARD error
    (exclusion-validation cases declare their expected class).
  * Determinism: no timestamps, no randomness — byte-stable output.

Category plan (new cases; 600-stage / 150-stage subset):
  integer arithmetic      70/13   conversions           70/13
  promotions              40/7    bitwise               50/9
  shifts                  40/9    pointers              50/10
  arrays                  40/7    structs/unions        50/9
  bitfields               40/7    function pointers     25/5
  variadic calls          25/5    recursion/stack       25/5
  control flow            45/9    volatile access       25/4
  initialisation          45/8                      total 640/120
  (M9.3a-ii erratum: the v1 docstring total said 570 — the per-category
  column sums to 640; the per-category counts are authoritative.)

Usage:
  gen_corpus.py            generate corpus150.json corpus600.json +
                          fixtures (corpus150.c, corpus600.c single
                          image, corpus600-bN.c batch splits when the
                          measured payload would exceed the ~23 KB
                          budget)
  gen_corpus.py --check    validate only (no writes)
  gen_corpus.py --single   write the single-image corpus600.c only
                          (measurement pass; no batch files)
  gen_corpus.py --out DIR  write ALL generated outputs under DIR
                          (disposable-output contract; D2 fix — the
                          flag is honoured, never a silent no-op).
                          Frozen corpus30.json stays a read-only input.
  Unknown arguments are a HARD error (D2: never silent).
"""

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import evaluator as EV  # independent oracle — expected values come from it

GENERATOR_VERSION = "1"
CORPUS_VERSION = "2"
FROZEN_DATE = "2026-12-25"

FROZEN_JSON = os.path.join(HERE, "corpus30.json")

# --------------------------------------------------------------------------
# AST helpers
# --------------------------------------------------------------------------


def lit(v, t, ename=None):
    a = ["lit", v, t]
    if ename:
        a.append(ename)
    return a


def var(n):
    return ["var", n]


def cast(t, sub):
    return ["cast", t, sub]


def bin(op, l, r):
    return ["bin", op, l, r]


def un(op, sub):
    return ["un", op, sub]


def comma(a, b):
    return ["comma", a, b]


def assign(n, sub):
    return ["assign", n, sub]


def idx(arr, i):
    return ["idx", arr, i]


def addr(arr, i):
    return ["addr", arr, i]


def ptrsub(a, b):
    return ["ptrsub", a, b]


def nulllit():
    return ["nulllit"]


def fpaddr(f):
    return ["fpaddr", f]


def callfp(fp, args):
    return ["callfp", fp, args]


def call(f, args, vargs=None, c_text=None):
    a = ["call", f, args]
    if vargs is not None or c_text:
        a.append(vargs if vargs is not None else [])
    if c_text:
        a.append({"c_text": c_text})    # e[4] marker; stripped by printer
    return a


def sizeof(l):
    return ["abi_sizeof", l]


def offset(l, f):
    return ["abi_offset", l, f]


def cond(c, a, b):
    return ["cond", c, a, b]


def param(n):
    return ["param", n]


def loop(v, start, end, step, body):
    return ["loop", v, lit(start, "int"), lit(end, "int"),
            lit(step, "int"), body]


def sw(scrut, cases):
    return ["switch", scrut, cases]


def BREAK():
    return ["break"]


def vararg(i, t=None):
    a = ["vararg", i]
    if t:
        a.append(t)
    return a


def structval(layout, fields):
    return ["structval", layout, fields]


def sfield(target, field):
    return ["sfield", target, field]


def sref(v):
    return ["sref", v]


def unwrite(u, m, v):
    return ["unwrite", u, m, v]


def unread(u, m):
    return ["unread", u, m]


# --------------------------------------------------------------------------
# C printing (from the AST — one source, two outputs)
# --------------------------------------------------------------------------

LIT_SUFFIX = {
    "int": "", "unsigned int": "u", "long": "L", "unsigned long": "uL",
    "long long": "LL", "unsigned long long": "ULL",
}

# measured packed ABI (targets/model-b, probes 2026-12-25; abi.c evidence)
STRUCT_CTYPE = {
    "struct_S": "struct { uint8_t a; uint16_t b; uint32_t c; uint8_t d; }",
    "struct_P": "struct { uint8_t a; uint16_t b; }",
    "struct_N": "struct { struct P p; uint16_t c; }",
    "struct_BF2": "struct { int8_t x:4; uint8_t y:4; }",
    "struct_BF3": "struct { uint16_t hi:8; uint16_t lo:8; }",
    "struct_BF4": "struct { uint8_t :0; uint8_t b:4; }",
    "union_U": "union { uint16_t u; uint8_t bytes[2]; }",
}
# fixture variable used for abi_offset (measured packed offsets)
OFFSET_VAR = {"struct_S": "s", "struct_P": "sp", "struct_N": "sn"}

# nested compound-literal field layouts (structval printing; M9.3a-ii —
# stage-150 never exercised a nested structval, so this was latent)
FIELD_LAYOUT = {"struct_N": {"p": "struct_P"}}

# Named fixture struct types for COMPOUND-LITERAL printing (M9.3a-ii):
# nominal typing — a literal passed to a `struct P` parameter / assigned
# to a `struct P` field MUST be of type `struct P`. STRUCT_CTYPE stays
# anonymous because stage-150 sizeof() printing depends on it
# (byte-stability); literals never appear in stage-150 records.
STRUCT_LITERAL_TYPE = {"struct_P": "struct P", "struct_N": "struct N"}


def _structval_field(layout, field, v):
    if isinstance(v, dict):
        sub = FIELD_LAYOUT[layout][field]
        inner = ", ".join(".%s = %d" % (f, nv) for f, nv in v.items())
        return "((%s){ %s })" % (STRUCT_LITERAL_TYPE[sub], inner)
    return "%d" % v

WIDTH_CAST = {1: "uint8_t", 2: "uint16_t", 4: "uint32_t", 8: "uint64_t"}


def lit_c(v, t, ename=None):
    if ename:
        return ename
    return "%d%s" % (v, LIT_SUFFIX[t])


def c_expr(ast, cvar=None):
    k = ast[0]
    if k == "lit":
        return lit_c(ast[1], ast[2], ast[3] if len(ast) > 3 else None)
    if k == "var":
        return (cvar or {}).get(ast[1], ast[1])
    if k == "cast":
        return "((%s)(%s))" % (ast[1], c_expr(ast[2], cvar))
    if k == "bin":
        return "(%s %s %s)" % (c_expr(ast[2], cvar), ast[1],
                               c_expr(ast[3], cvar))
    if k == "un":
        return "(%s%s)" % (ast[1], c_expr(ast[2], cvar))
    if k == "comma":
        return "(%s, %s)" % (c_expr(ast[1], cvar), c_expr(ast[2], cvar))
    if k == "assign":
        return "(%s = %s)" % (ast[1], c_expr(ast[2], cvar))
    if k == "idx":
        return "%s[%s]" % (ast[1], c_expr(ast[2], cvar))
    if k == "addr":
        return "&%s[%s]" % (ast[1], c_expr(ast[2], cvar))
    if k == "ptrsub":
        return "(%s - %s)" % (c_expr(ast[1], cvar), c_expr(ast[2], cvar))
    if k == "nulllit":
        return "NULL"
    if k == "fpaddr":
        return ast[1]
    if k == "callfp":
        return "(*%s)(%s)" % (c_expr(ast[1], cvar),
                              _args_c(ast[2], cvar))
    if k == "call":
        if len(ast) > 4 and isinstance(ast[4], dict):
            return ast[4]["c_text"]          # explicit call-text override
        args = ast[2] if len(ast) > 2 else []
        return "%s(%s)" % (ast[1], _args_c(args, cvar))
    if k == "abi_sizeof":
        return "sizeof(%s)" % STRUCT_CTYPE[ast[1]]
    if k == "abi_offset":
        v = OFFSET_VAR[ast[1]]
        return "(char *)&%s.%s - (char *)&%s" % (v, ast[2], v)
    if k == "cond":
        return "(%s ? %s : %s)" % (c_expr(ast[1], cvar), c_expr(ast[2], cvar),
                                   c_expr(ast[3], cvar))
    if k == "param":
        return ast[1]
    if k == "sref":
        return ast[1]
    if k == "sfield":
        return "(%s).%s" % (c_expr(ast[1], cvar), ast[2])
    if k == "structval":
        inner = ", ".join(".%s = %s" % (f, _structval_field(ast[1], f, v))
                          for f, v in ast[2].items())
        return "((%s){ %s })" % (STRUCT_LITERAL_TYPE[ast[1]], inner)
    if k == "unwrite":
        return "(%s.%s = %s)" % (ast[1], ast[2], c_expr(ast[3], cvar))
    if k == "unread":
        return "%s.%s" % (ast[1], ast[2])
    raise SystemExit("gen_corpus: no C printer for node %r" % (ast,))


def _args_c(args, cvar):
    return ", ".join(c_expr(a, cvar) for a in args)


def c_loop_stmt(ast, cvar):
    """('loop', v, start, end, step, body) -> C for-statement.
    Wider counter than uint8_t (uint32_t), explicit termination (rule).
    The body may itself be a loop node (nested loops — M9.3a-ii:
    stage-150 never exercised nesting, so this was latent)."""
    v = ast[1]
    s, e, st = ast[2][1], ast[3][1], ast[4][1]
    if st > 0:
        cond = "%s < %d" % (v, e)
    else:
        cond = "%s > %d" % (v, e)
    b = ast[5]
    if b[0] == "loop":
        body_c = c_loop_stmt(b, cvar)
    else:
        body_c = c_expr(b, cvar) + ";"
    return "for (uint32_t %s = %d; %s; %s += %d) { %s; }" % (
        v, s, cond, v, st, body_c)


def c_switch_stmt(ast, cvar):
    out = ["switch (%s) {" % c_expr(ast[1], cvar)]
    for case in ast[2]:
        label = "default:" if case[0] is None else "case %d:" % case[0]
        out.append("  %s" % label)
        for stmt in case[1]:
            if stmt[0] == "break":
                out.append("    break;")
            else:
                out.append("    %s;" % c_expr(stmt, cvar))
    out.append("}")
    return "\n".join(out)


# --------------------------------------------------------------------------
# Fixture emission
# --------------------------------------------------------------------------

FUNC_C = {
    "f22": "static uint16_t f22(void) { return 22u; }",
    "f33": "static uint16_t f33(void) { return 33u; }",
    "fact": "static int fact(int n) { return n <= 1 ? 1 : n * fact(n - 1); }",
    "iseven": "static int iseven(int n) { return n == 0 ? 1 : isodd(n - 1); }",
    "isodd": "static int isodd(int n) { return n == 0 ? 0 : iseven(n - 1); }",
    "deep16": ("static int deep16(int n) { int pad[16]; pad[0] = n; "
               "pad[15] = n; return n <= 0 ? 0 : 1 + deep16(n - 1); }"),
    "vsum_u8": ("static int vsum_u8(int a, ...) { va_list ap; "
                "va_start(ap, a); int v = va_arg(ap, int); va_end(ap); "
                "return a + v; }"),
    "vsum_u16": ("static unsigned int vsum_u16(int a, ...) { va_list ap; "
                 "va_start(ap, a); unsigned int v = va_arg(ap, unsigned int); "
                 "va_end(ap); return (unsigned int)a + v; }"),
    "vsum_u32": ("static uint32_t vsum_u32(int a, ...) { va_list ap; "
                 "va_start(ap, a); uint32_t v = va_arg(ap, uint32_t); "
                 "va_end(ap); return (uint32_t)a + v; }"),
    "vtwice": ("static int vtwice(int n, ...) { va_list ap; "
               "va_start(ap, n); int s = va_arg(ap, int); va_end(ap); "
               "va_start(ap, n); int t = va_arg(ap, int); va_end(ap); "
               "return s + t; }"),
    "byvalp": ("static uint16_t byvalp(struct P p) { "
               "return (uint16_t)(p.a + p.b); }"),
    "retP": ("static struct P retP(void) { struct P q; q.a = 9; q.b = 100; "
             "return q; }"),
    "byvalN": ("static uint16_t byvalN(struct N n) { "
               "return (uint16_t)n.p.b; }"),
}
FUNC_C_ORDER = ["f22", "f33", "fact", "iseven", "isodd", "deep16",
                "vsum_u8", "vsum_u16", "vsum_u32", "vtwice", "byvalp",
                "retP", "byvalN"]

# Frozen-record fixture statements not derivable from the AST (L3 precedent:
# corpus30.c hand-wrote the bitfield writes into expr_c). A4 needs its fp
# designator declared. L3's frozen expr_c embeds the writes as text; the
# fixture emits the writes as statements + the final expression.
FROZEN_STMTS = {
    "L3": ["bf.a = 1u;", "bf.b = 31u;"],
    "A4": ["uint16_t (*fp)(void) = pick;"],
}
FROZEN_EXPR_OVERRIDE = {
    "L3": "bf.a * 32 + bf.b",
    "Q1": "vside",     # frozen expr_c is documentation prose; the prelude
    "Q2": "vside",     # carries the observable (corpus30.c hand-wrote both)
}


def fixture_body(cases):
    """Emit the main() body lines for one corpus (frozen + new records)."""
    lines = []
    for case in cases:
        cid = case["id"]
        if not case.get("executed", True):
            lines.append("    /* %s — excluded (%s) */"
                         % (cid, case.get("rule", "")[:60]))
            continue
        lines.append("    /* %s */" % cid)
        for s in FROZEN_STMTS.get(cid, []):
            lines.append("    " + s)
        for s in case.get("stmts", []):
            lines.append("    " + s)
        for pre in case.get("prelude", []):
            lines.append("    (void)(%s);" % c_expr(pre))
        form = case.get("form", "expr")
        if form == "expr":
            if case.get("frozen"):
                expr = FROZEN_EXPR_OVERRIDE.get(cid, case["expr_c"])
            else:
                expr = c_expr(case["ast"], case.get("cvar"))
        elif form in ("loop", "switch"):
            stmts_c = (c_loop_stmt if form == "loop" else c_switch_stmt)(
                case["ast"][1], case.get("cvar"))
            lines.append("    " + stmts_c)
            expr = c_expr(case["ast"][2], case.get("cvar"))
        elif form == "raw":
            expr = case["final_c"]
        else:
            raise SystemExit("gen_corpus: bad form %r" % form)
        w = EV.ty(case["type"]).width // 8
        lines.append("    emit_n((uint64_t)(%s)(%s), %d);"
                     % (WIDTH_CAST[w], expr, w))
    return lines


def emit_fixture(path, corpus, cases):
    statics = corpus["statics"]
    arrays = corpus["arrays"]
    out = []
    out.append("/* GENERATED by tests/qual/gen_corpus.py v%s — DO NOT EDIT."
               % GENERATOR_VERSION)
    out.append(" * Corpus %s (%s); expected values live OUTSIDE this file:"
               % (corpus["corpus_id"], FROZEN_DATE))
    out.append(" * tests/qual/evaluator.py over the corpus JSON (independent"
               " target-width oracle).")
    out.append(" * Frame: 'E' + per-case hex (width = result-type width) +"
               " '!'; no trailing newline.")
    out.append(" * Volatile operands limit constant folding (M9.1"
               " discipline). Wider-than-uint8_t loop")
    out.append(" * counters with explicit termination (M9.3 sweep rule)."
               " */")
    out.append("#include <stdint.h>")
    out.append("#include <stddef.h>")
    out.append("#include <stdarg.h>")
    out.append("#include <bbc/mos.h>")
    out.append("")
    out.append("enum E { EA = 0, EB = 7, EC = 300 };")
    out.append("struct P { uint8_t a; uint16_t b; };")
    out.append("struct N { struct P p; uint16_t c; };")
    out.append("union U { uint16_t u; uint8_t bytes[2]; };")
    out.append("struct BF2 { int8_t x:4; uint8_t y:4; };")
    out.append("struct BF3 { uint16_t hi:8; uint16_t lo:8; };")
    out.append("struct BF4 { uint8_t :0; uint8_t b:4; };")
    out.append("")
    # prototypes (fptab + mutual recursion need them before definitions)
    out.append("static uint16_t pick(void);")
    out.append("static int bump(void);")
    out.append("static uint16_t f22(void);")
    out.append("static uint16_t f33(void);")
    out.append("static int fact(int n);")
    out.append("static int iseven(int n);")
    out.append("static int isodd(int n);")
    out.append("static int deep16(int n);")
    out.append("static int vsum_u8(int a, ...);")
    out.append("static unsigned int vsum_u16(int a, ...);")
    out.append("static uint32_t vsum_u32(int a, ...);")
    out.append("static int vtwice(int n, ...);")
    out.append("static uint16_t byvalp(struct P p);")
    out.append("static struct P retP(void);")
    out.append("static uint16_t byvalN(struct N n);")
    out.append("")
    # statics (frozen + v2)
    for name, st in statics.items():
        t = st["type"]
        if st.get("bss"):
            if t == "pointer":
                out.append("static %s *volatile %s;" % ("uint16_t", name))
            else:
                out.append("static volatile %s %s;" % (t, name))
            continue
        if t == "pointer":
            out.append("static %s *volatile %s = NULL;" % ("uint16_t", name))
            continue
        out.append("static volatile %s %s = %s;"
                   % (t, name, c_literal(st["value"], t)))
    # struct/union instances (measured packed layouts; struct S tagged so
    # the frozen L1 expr_c "sizeof(struct S)" compiles)
    out.append("static struct S { uint8_t a; uint16_t b; uint32_t c;"
               " uint8_t d; } s;")
    out.append("static struct { uint8_t a:3; uint8_t b:5; } bf;")
    out.append("static struct P sp; static struct N sn; static union U su;")
    out.append("static struct BF2 bf2; static struct BF3 bf3;"
               " static struct BF4 bf4;")
    # arrays
    for name, arr in arrays.items():
        t = arr["type"]
        vals = arr["values"]
        if t == "funcptr":
            out.append("static uint16_t (*const %s[%d])(void) = { %s };"
                       % (name, len(vals), ", ".join(vals)))
        elif t == "char":
            s = "".join(chr(v) for v in vals)
            out.append("static const char %s[] = \"%s\";" % (name, s))
        elif name == "carr":
            out.append("static const uint16_t %s[%d] = { %s };"
                       % (name, len(vals),
                          ", ".join(c_literal(v, t) for v in vals)))
        else:
            out.append("static volatile %s %s[%d] = { %s };"
                       % (t, name, len(vals),
                          ", ".join(c_literal(v, t) for v in vals)))
    out.append("")
    # functions
    out.append("static uint16_t pick(void) { return vforty; }")
    out.append("static int bump(void) { vside = 1u; return 1; }")
    for f in FUNC_C_ORDER:
        out.append(FUNC_C[f])
    out.append("")
    out.append("static void emit_n(uint64_t v, int nbytes) {")
    out.append("    int shift = (nbytes * 2 - 1) * 4;")
    out.append("    for (; shift >= 0; shift -= 4)")
    out.append("        oswrch((uint8_t)\"0123456789ABCDEF\""
               "[(v >> shift) & 15u]);")
    out.append("}")
    out.append("")
    out.append("int main(void) {")
    out.append("    oswrch('E');")
    out.extend(fixture_body(cases))
    out.append("    oswrch('!');")
    out.append("    return 0;")
    out.append("}")
    with open(path, "w") as fh:
        fh.write("\n".join(out) + "\n")


def c_literal(v, t):
    """C literal for a corpus static/element of type t (stdint names)."""
    if t == "pointer":
        return "NULL"
    suf = {"uint8_t": "u", "int8_t": "", "uint16_t": "u", "int16_t": "",
           "uint32_t": "ul", "int32_t": "l", "uint64_t": "ull",
           "int64_t": "ll", "char": "", "unsigned char": "u",
           "short": "", "unsigned short": "u", "int": "",
           "unsigned int": "u", "long": "l", "unsigned long": "ul",
           "long long": "ll", "unsigned long long": "ull"}
    if t == "char":
        return "(char)%d" % v
    return "%d%s" % (v, suf[t])


# --------------------------------------------------------------------------
# v2 environment (statics/arrays/funcs/structs/unions/abi_facts additions)
# --------------------------------------------------------------------------

STATICS_V2 = [
    # (name, type, value, bss)
    ("vobs", "uint16_t", 0, False),
    ("vobs2", "uint16_t", 0, False),
    ("swr2", "uint16_t", 0, False),
    ("bss1", "uint16_t", None, True),
    ("bss2", "uint16_t", None, True),
    ("wptr", "pointer", None, True),          # BSS pointer -> NULL
    ("b00", "uint8_t", 0, False),
    ("bff", "uint8_t", 255, False),
    ("s7f", "int8_t", 127, False),
    ("s80", "int8_t", -128, False),
    ("sff", "int8_t", -1, False),
    ("w00", "uint16_t", 0, False),
    ("w01", "uint16_t", 1, False),
    ("wff", "uint16_t", 255, False),
    ("w0100", "uint16_t", 256, False),
    ("wffff", "uint16_t", 65535, False),
    ("w7fff", "int16_t", 32767, False),
    ("w8000", "int16_t", -32768, False),
    ("wabcd", "uint16_t", 43981, False),
    ("lmax", "int32_t", 2147483647, False),
    ("lmin", "int32_t", -2147483648, False),
    ("lu32max", "uint32_t", 4294967295, False),
    ("q32", "uint64_t", 4294967296, False),
    # bitfield pseudo-statics (evaluator-side; fixture writes real bitfields
    # via stmts — L3 precedent; cvar maps pseudo -> bitfield member)
    ("bf2x", "int8_t", -1, False),
    ("bf2y", "uint8_t", 15, False),
    ("bf3hi", "uint16_t", 171, False),
    ("bf3lo", "uint16_t", 205, False),
    ("bf4b", "uint8_t", 12, False),
    ("bf1a", "uint8_t", 3, False),
    ("bf1b", "uint8_t", 17, False),
]

ARRAYS_V2 = [
    ("m2", "uint16_t", [10, 20, 30, 40, 50, 60]),     # 2x3 flat
    ("strlit", "char", [65, 66, 67]),                  # "ABC"
    ("carr", "uint16_t", [7, 8, 9]),                   # const array
    ("varr2", "uint16_t", [0, 9, 0, 0]),               # { [1] = 9 }
    ("fptab", "funcptr", ["pick", "f22", "f33"]),      # callback table
]

FUNCS_V2 = {
    "f22": {"ret": "uint16_t", "body": ["lit", 22, "int"]},
    "f33": {"ret": "uint16_t", "body": ["lit", 33, "int"]},
    "fact": {"ret": "int", "params": [["n", "int"]],
             "body": ["cond",
                      ["bin", "<=", ["param", "n"], ["lit", 1, "int"]],
                      ["lit", 1, "int"],
                      ["bin", "*", ["param", "n"],
                       ["call", "fact",
                        [["bin", "-", ["param", "n"], ["lit", 1, "int"]]]]]]},
    "iseven": {"ret": "int", "params": [["n", "int"]],
               "body": ["cond",
                        ["bin", "==", ["param", "n"], ["lit", 0, "int"]],
                        ["lit", 1, "int"],
                        ["call", "isodd",
                         [["bin", "-", ["param", "n"], ["lit", 1, "int"]]]]]},
    "isodd": {"ret": "int", "params": [["n", "int"]],
              "body": ["cond",
                       ["bin", "==", ["param", "n"], ["lit", 0, "int"]],
                       ["lit", 0, "int"],
                       ["call", "iseven",
                        [["bin", "-", ["param", "n"], ["lit", 1, "int"]]]]]},
    "deep16": {"ret": "int", "params": [["n", "int"]],
               "body": ["cond",
                        ["bin", "<=", ["param", "n"], ["lit", 0, "int"]],
                        ["lit", 0, "int"],
                        ["bin", "+", ["lit", 1, "int"],
                         ["call", "deep16",
                          [["bin", "-", ["param", "n"], ["lit", 1, "int"]]]]]]},
    "vsum_u8": {"ret": "int", "params": [["a", "int"]],
                "body": ["bin", "+", ["param", "a"], ["vararg", 0]]},
    "vsum_u16": {"ret": "unsigned int", "params": [["a", "int"]],
                 "body": ["cast", "unsigned int",
                          ["bin", "+", ["param", "a"],
                           ["vararg", 0, "unsigned int"]]]},
    "vsum_u32": {"ret": "unsigned long", "params": [["a", "int"]],
                 "body": ["cast", "uint32_t",
                          ["bin", "+", ["cast", "uint32_t", ["param", "a"]],
                           ["vararg", 0, "uint32_t"]]]},
    # repeated va_start: the second pass RE-READS the first vararg
    "vtwice": {"ret": "int", "params": [["n", "int"]],
               "body": ["bin", "+", ["vararg", 0], ["vararg", 0]]},
    "byvalp": {"ret": "uint16_t", "params": [["p", "struct_P"]],
               "body": ["bin", "+", ["sfield", ["param", "p"], "a"],
                        ["sfield", ["param", "p"], "b"]]},
    "retP": {"ret": "struct_P",
             "body": ["structval", "struct_P", {"a": 9, "b": 100}]},
    "byvalN": {"ret": "uint16_t", "params": [["n", "struct_N"]],
               "body": ["sfield", ["sfield", ["param", "n"], "p"], "b"]},
}

STRUCTS_V2 = {
    "sp": {"layout": "struct_P", "values": {"a": 1, "b": 515}},
    "sn": {"layout": "struct_N",
           "values": {"p": {"a": 2, "b": 300}, "c": 7}},
}

UNIONS_V2 = {"su": {"u": 0}}

# measured packed ABI facts (probes 2026-12-25 — artifacts in report; the
# fixture declares the SAME C structs, so layout agreement is testable)
ABI_V2 = {
    "struct_P": {"size": 3, "fields": {"a": 0, "b": 1},
                 "ftypes": {"a": "uint8_t", "b": "uint16_t"},
                 "source": "measured packed (abi.c probe: size 3, a@0 b@1)"},
    "struct_N": {"size": 5, "fields": {"p": 0, "c": 3},
                 "ftypes": {"p": "struct_P", "c": "uint16_t"},
                 "source": "measured packed (abi.c probe: size 5, p@0 c@3)"},
    "union_U": {"size": 2, "fields": {},
                "source": "measured (abi.c probe: union {u16;u8[2]} size 2)"},
    "struct_BF2": {"size": 1, "fields": {},
                   "source": "measured (abi.c probe: {i8:4,u8:4} size 1)"},
    "struct_BF3": {"size": 2, "fields": {},
                   "source": "measured (abi.c probe: {u16:8,u16:8} size 2)"},
    "struct_BF4": {"size": 1, "fields": {},
                   "source": "measured (abi.c probe: {u8:0,u8:4} size 1)"},
}

# --------------------------------------------------------------------------
# Category builders — each returns an ordered list of case specs; the FIRST
# n150 entries form the stage-150 subset (executed cases first, exclusion
# validations last). Counts are proposals (plan §5 M9.3), enforced exactly.
# --------------------------------------------------------------------------


def lit_t(v):
    """C decimal-literal type on THIS target (int 16, long 32, long long
    64): first signed type that represents the value, else unsigned long
    long (C99 6.4.4.1)."""
    if -32768 <= v <= 32767:
        return "int"
    if -(2 ** 31) <= v <= 2 ** 31 - 1:
        return "long"
    if -(2 ** 63) <= v <= 2 ** 63 - 1:
        return "long long"
    return "unsigned long long"


def mk(ast, rule, **kw):
    spec = {"ast": ast, "rule": rule, "executed": True, "expected": None,
            "stmts": [], "prelude": [], "form": "expr"}
    spec.update(kw)
    return spec


def excl(ast, rule, cls, reason):
    """Exclusion-validation case (S5/LD precedent): evaluator-only, never
    executed on target; the expected Reject/Ledger class is asserted."""
    return {"ast": ast, "rule": rule, "executed": False, "expected": cls,
            "stmts": [], "prelude": [], "form": "expr",
            "excl_reason": reason}


def b_arith():
    """Integer arithmetic: 0, ±1, min/max, carry/borrow across bytes,
    multiplication and valid division (plan boundaries)."""
    c = []
    # carry/borrow across bytes (u16)
    c += [
        mk(bin("+", var("wff"), var("w01")),
           "Carry across bytes: 0x00FF + 0x0001 = 0x0100 (u16 add)."),
        mk(bin("-", var("w0100"), var("wff")),
           "Borrow across bytes: 0x0100 - 0x00FF = 1 (u16 sub)."),
        mk(bin("-", var("w00"), var("w01")),
           "Borrow wrap: 0x0000 - 0x0001 = 0xFFFF (unsigned mod 2^16)."),
        mk(bin("+", var("wffff"), var("w01")),
           "Wrap at max: 0xFFFF + 1 = 0 (unsigned int arithmetic)."),
        mk(bin("+", cast("uint16_t", var("w7fff")), var("w01")),
           "0x7FFF + 1 as UNSIGNED (int 16-bit cannot hold 32768; "
           "unsigned arithmetic defined)."),
    ]
    # min/max + zero
    c += [
        mk(bin("+", var("w00"), var("w01")), "Zero + 1 (0, ±1 boundary)."),
        mk(bin("*", var("w00"), var("wffff")), "0 * max = 0."),
        mk(bin("*", var("wffff"), var("w01")), "max * 1 = max."),
        mk(bin("+", var("s80"), var("sff")),
           "int8 min + int8(-1) promoted to int: -128 + -1 = -129 "
           "representable in int."),
        mk(bin("+", var("bff"), var("bff")),
           "uint8 max + uint8 max promote to int: 255 + 255 = 510."),
    ]
    # multiplication (u16, defined)
    c += [
        mk(bin("*", var("wff"), var("wff")),
           "Multiplication: 255 * 255 = 65025 < 2^16 (unsigned int)."),
        mk(bin("*", var("w0100"), var("w0100")),
           "Multiplication wrap: 256 * 256 = 65536 mod 2^16 = 0."),
        mk(bin("*", var("wff"), var("w0100")),
           "Multiplication: 255 * 256 = 65280."),
    ]
    # division (valid only)
    c += [
        mk(bin("/", var("wffff"), lit(256, "int")),
           "Valid division: 65535 / 256 = 255 (unsigned)."),
        mk(bin("%", var("wffff"), lit(256, "int")),
           "Valid modulo: 65535 % 256 = 255."),
        mk(bin("/", lit(1000, "int"), lit(7, "int")),
           "Signed division truncation toward zero: 1000 / 7 = 142."),
        mk(bin("/", un("-", lit(1000, "int")), lit(7, "int")),
           "Signed division: -1000 / 7 = -142 (toward zero)."),
        mk(bin("%", un("-", lit(1000, "int")), lit(7, "int")),
           "Signed remainder: -1000 % 7 = -1000 - (-142*7) = -6."),
        mk(bin("/", var("lmax"), lit(2, "int")),
           "int32 max / 2 = 1073741823 (32-bit long)."),
        mk(bin("/", var("lmin"), lit(2, "int")),
           "int32 min / 2 = -1073741824."),
        mk(bin("/", var("lu32max"), lit(65536, "int")),
           "uint32 max / 65536 = 65535."),
        mk(bin("+", var("q32"), var("v32a")),
           "64-bit: 2^32 + 4000000000 = 8294967296 (< 2^64)."),
    ]
    # parameterised boundary-pair block (carry/borrow/min/max combos;
    # deduplicated by (op, lhs, rhs) signature)
    pairs = [("wff", "w01"), ("w0100", "wff"), ("wffff", "w0100"),
             ("wabcd", "w0100"), ("w00", "w01"), ("wffff", "wff"),
             ("w0100", "w01"), ("wabcd", "wff"), ("wff", "w0100"),
             ("wabcd", "w00"), ("wffff", "w00"), ("w00", "wffff"),
             ("wff", "wff"), ("w0100", "w00")]
    sigs = set()
    for op in ("+", "-", "*"):
        for l, r in pairs:
            sig = (op, l, r)
            if sig in sigs:
                continue
            sigs.add(sig)
            c.append(mk(bin(op, var(l), var(r)),
                        "Boundary pair %s %s %s (u16 statics; carry/borrow/"
                        "min/max combos)." % (l, op, r)))
    for op, l, r in (("+", "bff", "s7f"), ("-", "s7f", "sff"),
                     ("*", "bff", "sff"), ("+", "sff", "s7f"),
                     ("-", "bff", "b00"), ("+", "s80", "s7f")):
        c.append(mk(bin(op, var(l), var(r)),
                    "8-bit boundary pair %s %s %s (promoted to int)."
                    % (l, op, r)))
    for op, l, r in (("-", "lmax", "w01"), ("+", "lmin", "w0100"),
                     ("/", "lmax", "w0100"), ("/", "lmin", "w01"),
                     ("%", "lmax", "w0100"), ("/", "lu32max", "w0100"),
                     ("+", "q32", "v32b"), ("-", "q32", "v32a"),
                     ("*", "q32", "lit2")):
        if r == "lit2":
            ast = bin(op, var(l), lit(2, "int"))
        else:
            ast = bin(op, var(l), var(r))
        c.append(mk(ast, "Wider-width boundary pair %s %s %s."
                    % (l, op, r)))
    # exclusions (stage 600 only)
    c += [
        excl(bin("+", cast("int16_t", var("w7fff")), lit(1, "int")),
             "Signed overflow exclusion: int16 32767 + 1 unrepresentable.",
             "Reject", "signed overflow (LD4 class)"),
        excl(bin("*", cast("uint8_t", lit(200, "int")),
                 cast("uint8_t", lit(200, "int"))),
             "Promotion overflow exclusion: uint8 200*200 promote to int, "
             "40000 unrepresentable (LD5 class).",
             "Reject", "signed overflow via promotion (LD5 class)"),
        excl(bin("/", lit(1, "int"), lit(0, "int")),
             "Zero divisor exclusion (Division rule).",
             "Reject", "zero divisor"),
        excl(bin("/", cast("int16_t", var("w8000")), un("-", lit(1, "int"))),
             "Unrepresentable signed quotient exclusion (LD6 class): "
             "INT16_MIN / -1.",
             "Reject", "unrepresentable quotient"),
    ]
    return c


def b_conv():
    """Signed/unsigned conversions: 7F/80, FF/100, 7FFF/8000, FFFF/10000,
    widening and narrowing (plan boundaries)."""
    c = []
    # 7F/80 + FF/100 (8-bit)
    c += [
        mk(cast("uint8_t", lit(127, "int")), "7F -> uint8_t: 127."),
        mk(cast("uint8_t", lit(128, "int")), "80 -> uint8_t: 128."),
        mk(cast("uint8_t", un("-", lit(1, "int"))),
           "FF source -> uint8_t: -1 mod 256 = 255."),
        mk(cast("uint8_t", lit(255, "int")), "FF -> uint8_t: 255."),
        mk(cast("uint8_t", lit(256, "int")), "100 -> uint8_t: 256 mod 256 = 0."),
        mk(cast("int8_t", lit(127, "int")), "7F -> int8_t: 127 (in range)."),
        mk(cast("int8_t", un("-", lit(128, "int"))),
           "80 -> int8_t: -128 (in range)."),
        mk(cast("int8_t", un("-", lit(1, "int"))), "-1 -> int8_t: -1."),
        mk(cast("char", lit(200, "int")),
           "200 -> plain char: target char is UNSIGNED -> 200 "
           "(host divergence class, R4 rule)."),
        mk(cast("char", un("-", lit(128, "int"))),
           "-128 -> plain char (unsigned): 128."),
        mk(cast("char", lit(127, "int")), "127 -> plain char: 127."),
    ]
    # 7FFF/8000 + FFFF/10000 (16-bit)
    c += [
        mk(cast("uint16_t", lit(32767, "int")), "7FFF -> uint16_t: 32767."),
        mk(cast("uint16_t", lit(32768, "int")), "8000 -> uint16_t: 32768."),
        mk(cast("uint16_t", un("-", lit(1, "int"))),
           "FFFF source -> uint16_t: -1 mod 2^16 = 65535."),
        mk(cast("uint16_t", lit(65535, "int")), "FFFF -> uint16_t: 65535."),
        mk(cast("uint16_t", lit(65536, "int")),
           "10000 -> uint16_t: 65536 mod 2^16 = 0."),
        mk(cast("int16_t", lit(32767, "int")), "7FFF -> int16_t: 32767."),
        mk(cast("int16_t", un("-", lit(32768, "int"))),
           "8000 -> int16_t: -32768 (in range)."),
        mk(cast("int16_t", un("-", lit(1, "int"))), "-1 -> int16_t: -1."),
        mk(cast("int16_t", lit(30000, "int")), "Narrowing in range: 30000."),
        mk(cast("uint16_t", cast("int16_t", un("-", lit(1, "int")))),
           "Widening-then-read: (uint16_t)(int16_t)-1 = 65535."),
    ]
    # FFFF/10000 + 32-bit
    c += [
        mk(cast("uint32_t", lit(65535, "int")), "FFFF -> uint32_t: 65535."),
        mk(cast("uint32_t", lit(65536, "int")), "10000 -> uint32_t: 65536."),
        mk(cast("uint32_t", un("-", lit(1, "int"))),
           "FFFF/10000 -> uint32_t: -1 mod 2^32 = 4294967295."),
        mk(cast("uint32_t", lit(4294967295, "int")),
           "FFFFFFFF -> uint32_t: 4294967295."),
        mk(cast("uint32_t", lit(4294967296, "long long")),
           "100000000 -> uint32_t: 2^32 mod 2^32 = 0."),
        mk(cast("int32_t", lit(2147483647, "int")),
           "7FFFFFFF -> int32_t: 2147483647."),
        mk(cast("int32_t", un("-", lit(2147483648, "long long"))),
           "80000000 -> int32_t: -2147483648."),
        mk(cast("int32_t", un("-", lit(1, "int"))), "-1 -> int32_t: -1."),
        mk(cast("uint32_t", cast("int16_t", un("-", lit(1, "int")))),
           "Sign-extending narrowing chain: (uint32_t)(int16_t)-1 = "
           "4294967295."),
        mk(cast("int32_t", var("wffff")),
           "Widening: uint16 65535 -> int32 (long represents it)."),
    ]
    # 64-bit + chains
    c += [
        mk(cast("uint64_t", un("-", lit(1, "int"))),
           "-1 -> uint64_t: 2^64 - 1."),
        mk(cast("uint64_t", var("q32")), "2^32 -> uint64_t: 4294967296."),
        mk(cast("uint8_t", cast("uint16_t", cast("uint32_t", lit(500, "int")))),
           "Narrowing chain: 500 -> u32 -> u16 -> u8 = 244."),
        mk(cast("uint64_t", cast("uint32_t", cast("uint16_t", lit(65535, "int")))),
           "Widening chain: 65535 -> u16 -> u32 -> u64 = 65535."),
        mk(cast("int16_t", cast("int32_t", lit(30000, "int"))),
           "Narrowing in range via long: 30000."),
        mk(cast("uint8_t", cast("int8_t", un("-", lit(1, "int")))),
           "Signed-source narrowing chain: (uint8_t)(int8_t)-1 = 255."),
        mk(cast("int16_t", cast("int8_t", lit(127, "int"))),
           "Signed widening chain: (int16_t)(int8_t)127 = 127."),
    ]
    # parameterised value sets (guarantee count; distinct (dst, value))
    seen = set()
    for dst, vals in (
            ("uint8_t", [2, 254, 128]), ("int8_t", [2, -2, -127]),
            ("uint16_t", [2, 65534, 32768]), ("int16_t", [2, -2, -32767]),
            ("uint32_t", [2, 4294967294, 2147483648]),
            ("int32_t", [2, -2, -2147483647]),
            ("uint64_t", [2, 18446744073709551615 - 1])):
        for v in vals:
            key = (dst, v)
            if key in seen:
                continue
            seen.add(key)
            t = lit_t(v)
            c.append(mk(cast(dst, lit(v, t)),
                        "Boundary value set: %d -> %s." % (v, dst)))
    # M9.3a-ii widening (+12 executed; appended — stage-150 prefix frozen)
    c += [
        mk(cast("uint8_t", lit(383, "int")),
           "Narrowing 100+127: 383 -> uint8_t: 127."),
        mk(cast("uint8_t", lit(129, "int")),
           "Narrowing 80+1: 129 -> uint8_t: 129 (in range)."),
        mk(cast("int8_t", lit(100, "int")), "64 -> int8_t: 100 (in range)."),
        mk(cast("int8_t", un("-", lit(100, "int"))),
           "-100 -> int8_t: -100 (in range)."),
        mk(cast("uint16_t", lit(256, "int")), "0100 -> uint16_t: 256."),
        mk(cast("uint16_t", lit(32769, "int")),
           "8001 -> uint16_t: 32769 (boundary pair 8000/8001)."),
        mk(cast("int16_t", lit(32766, "int")), "7FFE -> int16_t: 32766."),
        mk(cast("int16_t", un("-", lit(32767, "int"))),
           "-32767 -> int16_t: -32767 (8001 pair, negative)."),
        mk(cast("uint32_t", lit(65537, "int")),
           "10001 -> uint32_t: 65537 (FFFF/10000 family)."),
        mk(cast("uint32_t", lit(2147483647, "int")),
           "7FFFFFFF -> uint32_t: 2147483647 (signed-representable "
           "widening)."),
        mk(cast("int32_t", lit(2147483646, "int")),
           "7FFFFFFE -> int32_t: 2147483646."),
        mk(cast("uint64_t", lit(4294967296, "long long")),
           "2^32 -> uint64_t: 4294967296 (long-long source literal)."),
    ]
    # exclusions: signed out-of-range -> LEDGER (never guessed)
    c += [
        excl(cast("int8_t", lit(128, "int")),
             "Out-of-range signed conversion: 128 -> int8_t (LD3 class).",
             "impl-defined", "signed conv out-of-range (LD3 class)"),
        excl(cast("int8_t", un("-", lit(129, "int"))),
             "Out-of-range signed conversion: -129 -> int8_t.",
             "impl-defined", "signed conv out-of-range"),
        excl(cast("int16_t", lit(32768, "int")),
             "Out-of-range signed conversion: 32768 -> int16_t (LD1 class).",
             "impl-defined", "signed conv out-of-range (LD1 class)"),
        excl(cast("int16_t", lit(65536, "int")),
             "Out-of-range signed conversion: 65536 -> int16_t.",
             "impl-defined", "signed conv out-of-range"),
        excl(cast("int32_t", lit(2147483648, "long long")),
             "Out-of-range signed conversion: 2^31 -> int32_t.",
             "impl-defined", "signed conv out-of-range"),
        excl(cast("signed char", lit(200, "int")),
             "Out-of-range signed char conversion: 200 (LD3 original).",
             "impl-defined", "signed char out-of-range (LD3 original)"),
    ]
    return c


def b_promo():
    """Promotions: character arithmetic, conditional operator, enum,
    bitfield and variadic promotions (plan boundaries)."""
    c = []
    c += [
        mk(bin("+", idx("strlit", lit(0, "int")), lit(1, "int")),
           "Character arithmetic: 'A' (65, plain char unsigned) + 1 = 66 "
           "promoted to int."),
        mk(bin("-", idx("strlit", lit(2, "int")), idx("strlit", lit(0, "int"))),
           "Character arithmetic: 'C' - 'A' = 1 (int)."),
        mk(bin("+", var("s80"), lit(1, "int")),
           "signed char promotion: -128 + 1 = -127 as int."),
        mk(bin("<", var("sff"), var("s7f")),
           "signed char comparison: -1 < 127 -> 1 (int)."),
        # conditional operator
        mk(cond(lit(1, "int"), lit(111, "int"), lit(222, "int")),
           "Conditional operator: true branch selected (int common type)."),
        mk(cond(lit(0, "int"), lit(111, "int"), lit(222, "int")),
           "Conditional operator: false branch selected."),
        mk(cond(bin("<", var("wffff"), var("w0100")), lit(5, "int"), lit(6, "int")),
           "Conditional operator: condition from comparison (0 -> second)."),
        mk(cond(lit(0, "int"), lit(300, "unsigned int"), lit(7, "int")),
           "Conditional operator type rule: pure branches -> usual_arith "
           "common type (unsigned int), value 7."),
        mk(["comma",
            assign("vside", lit(0, "int")),
            cond(bin("&&", lit(0, "int"), call("bump", [])), lit(1, "int"),
                 lit(2, "int"))],
           "Conditional + short-circuit: 0 && bump() -> bump NOT evaluated; "
           "cond selects second branch (2); comma resets vside first "
           "(self-contained across cases)."),
        # enum
        mk(bin("+", lit(7, "int", "EB"), lit(300, "int", "EC")),
           "Enum constants are int-compatible on target: EB + EC = 307."),
        mk(bin("==", lit(0, "int", "EA"), lit(0, "int")),
           "Enum EA == 0 -> 1 (int comparison)."),
        mk(cond(lit(7, "int", "EB"), lit(10, "int"), lit(20, "int")),
           "Enum in conditional: EB (7) truthy -> 10."),
        # bitfield promotions
        mk(bin("+", var("bf2x"), lit(1, "int")),
           "Bitfield promotion: int8_t x:4 = -1 sign-extends to int; "
           "-1 + 1 = 0."),
        mk(bin("+", var("bf3hi"), lit(0, "int")),
           "Bitfield promotion: uint16_t hi:8 = 171 promotes to int; +0."),
        mk(bin("<", var("bf2y"), lit(16, "int")),
           "Bitfield promotion: uint8_t y:4 = 15 < 16 -> 1."),
        # variadic default promotions
        mk(call("vsum_u8", [lit(1, "int")], [255],
                c_text="vsum_u8(1, (uint8_t)255)"),
           "Variadic default promotion: uint8_t arg 255 promotes to int; "
           "1 + 255 = 256."),
        mk(call("vsum_u8", [lit(0, "int")], [0],
                c_text="vsum_u8(0, (uint8_t)0)"),
           "Variadic default promotion: 0 + 0 = 0."),
    ]
    c += [
        mk(bin("+", var("vch1"), var("vch2")),
           "Character arithmetic (frozen R4 pattern, distinct pair check): "
           "plain char unsigned 200 + 56 = 256."),
        mk(cond(bin("<", var("s80"), lit(0, "int")), var("s7f"), var("sff")),
           "Conditional with promoted char operands: -128 < 0 is true -> "
           "select s7f = 127."),
        mk(bin("+", idx("strlit", lit(1, "int")), idx("strlit", lit(1, "int"))),
           "Repeated char read promotion: 'B' + 'B' = 132."),
        mk(call("vsum_u8", [lit(255, "int")], [1],
                c_text="vsum_u8(255, (uint8_t)1)"),
           "Variadic promotion boundary: 255 + 1 = 256 (int)."),
        # parameterised promotion block (enum / bitfield / char / cond)
        mk(bin("*", lit(7, "int", "EB"), lit(300, "int", "EC")),
           "Enum arithmetic: EB * EC = 2100 (int)."),
        mk(bin("-", lit(300, "int", "EC"), lit(0, "int", "EA")),
           "Enum difference: EC - EA = 300."),
        mk(bin("<", lit(7, "int", "EB"), lit(300, "int", "EC")),
           "Enum comparison: EB < EC -> 1."),
        mk(bin("+", lit(0, "int", "EA"), lit(7, "int", "EB")),
           "Enum sum: EA + EB = 7."),
        mk(cond(lit(7, "int", "EB"), lit(100, "int"), lit(200, "int")),
           "Cond with enum condition: EB truthy -> 100."),
        mk(cond(lit(0, "int", "EA"), lit(100, "int"), lit(200, "int")),
           "Cond with enum zero: EA false -> 200."),
        mk(bin("*", var("bf2y"), lit(16, "int")),
           "Bitfield promotion: y:4 = 15 * 16 = 240 (int)."),
        mk(bin("-", var("bf2x"), var("bf2y")),
           "Bitfield promotion difference: -1 - 15 = -16 (int)."),
        mk(bin("+", var("bf4b"), lit(1, "int")),
           "Bitfield promotion: b:4 = 12 + 1 = 13."),
        mk(bin(">>", var("bf3hi"), lit(8, "int")),
           "Bitfield promotion then shift: 171 >> 8 = 0."),
        mk(bin("+", idx("strlit", lit(0, "int")), idx("strlit", lit(2, "int"))),
           "Char arithmetic: 'A' + 'C' = 132 (unsigned char promotion)."),
        mk(bin("*", var("sff"), var("s7f")),
           "signed char promotion product: -1 * 127 = -127."),
        mk(bin("-", var("s80"), var("sff")),
           "signed char promotion difference: -128 - (-1) = -127."),
        mk(call("vsum_u8", [lit(1, "int")], [-1],
                c_text="vsum_u8(1, (int8_t)-1)"),
           "int8_t vararg promotes to int: 1 + (-1) = 0."),
        mk(call("vsum_u8", [lit(0, "int")], [200],
                c_text="vsum_u8(0, (uint8_t)200)"),
           "uint8_t vararg 200 promotes to int: 0 + 200 = 200."),
        mk(cond(bin("<", var("bf2x"), lit(0, "int")), var("bf2y"), var("bf4b")),
           "Cond with bitfield branches: -1 < 0 -> select y = 15."),
        mk(cond(bin("==", lit(0, "int", "EA"), lit(0, "int")),
                lit(7, "int"), lit(8, "int")),
           "Cond with enum equality: EA == 0 -> 7."),
        mk(bin("<<", lit(7, "int", "EB"), lit(4, "int")),
           "Enum promoted then shifted: 7 << 4 = 112 (int)."),
        mk(bin("*", idx("strlit", lit(0, "int")), idx("strlit", lit(1, "int"))),
           "Char product promotion: 'A' * 'B' = 65 * 66 = 4290 (int)."),
    ]
    return c


def b_bitwise():
    """Bitwise: complement, sparse/dense masks, byte operations, explicit
    unsigned result widths (plan boundaries)."""
    c = []
    c += [
        mk(un("~", var("b00")), "Complement: ~0 = -1 (int promotion)."),
        mk(un("~", var("bff")), "Complement: ~255 = -256 (int)."),
        mk(un("~", var("wffff")), "Complement: ~0xFFFF as unsigned int = 0."),
        mk(un("~", cast("uint16_t", var("wffff"))),
           "Complement explicit unsigned width: (uint16_t)~(uint16_t)0xFFFF "
           "= 0."),
        mk(un("~", var("s80")), "Complement: ~(-128) = 127 (int)."),
        mk(bin("&", var("wabcd"), lit(255, "int")),
           "Dense low mask: 0xABCD & 0x00FF = 0x00CD."),
        mk(bin("&", var("wabcd"), lit(0xFF00, "unsigned int")),
           "Dense high mask: 0xABCD & 0xFF00 = 0xAB00."),
        mk(bin("|", var("w00".replace("w00", "w0100")), var("wff")),
           "Byte OR: 0x0100 | 0x00FF = 0x01FF."),
        mk(bin("^", var("wffff"), lit(0xFFFF, "unsigned int")),
           "XOR dense: 0xFFFF ^ 0xFFFF = 0."),
        mk(bin("^", var("wabcd"), lit(0xFFFF, "unsigned int")),
           "XOR complement check: 0xABCD ^ 0xFFFF = 0x5432."),
        mk(bin("|", var("w00"), var("w00")), "OR zero: 0 | 0 = 0."),
        mk(bin("&", var("wffff"), var("w00")), "AND zero: max & 0 = 0."),
        # sparse masks
        mk(bin("&", var("wffff"), lit(1, "int")),
           "Sparse mask: 0xFFFF & 1 = 1 (bit 0)."),
        mk(bin("&", var("wffff"), lit(0x8000, "unsigned int")),
           "Sparse mask: 0xFFFF & 0x8000 = 0x8000 (bit 15)."),
        mk(bin("|", var("w00"), lit(0x8000, "unsigned int")),
           "Sparse set: 0 | 0x8000 = 0x8000."),
        mk(bin("^", var("wabcd"), lit(0x0001, "int")),
           "Sparse flip: 0xABCD ^ 1 = 0xABCC."),
        # byte operations
        mk(bin("|", bin(">>", var("wabcd"), lit(8, "int")),
                bin("<<", var("wabcd"), lit(8, "int"))),
           "Byte swap: (0xABCD >> 8) | (0xABCD << 8) = 0x00AB | 0xCD00 = "
           "0xCDAB (shifts on promoted unsigned int; OR mod 2^16)."),
        mk(bin(">>", var("wabcd"), lit(8, "int")),
           "Byte extract high: 0xABCD >> 8 = 0xAB."),
        mk(bin("&", var("wabcd"), lit(255, "int")),
           "Byte extract low: 0xABCD & 0xFF = 0xCD."),
        mk(bin("<<", var("wff"), lit(8, "int")),
           "Byte shift: 0x00FF << 8 = 0xFF00 (unsigned int)."),
        # explicit unsigned widths
        mk(cast("uint16_t", un("~", var("w00"))),
           "Explicit unsigned width: (uint16_t)~0 = 65535."),
        mk(cast("uint8_t", bin("&", var("wffff"), lit(255, "int"))),
           "Narrowing after mask: 0xFF."),
        mk(bin("*", bin("&", var("wffff"), lit(15, "int")), lit(4096, "int")),
           "Mask then multiply: 15 * 4096 = 61440 (< 2^16)."),
    ]
    c += [
        mk(bin("^", var("wffff"), var("wffff")), "XOR self: 0."),
        mk(un("~", var("w01")), "Complement: ~1 = -2 (int)."),
        mk(bin("&", var("w0100"), lit(0xFF00, "unsigned int")),
           "High mask on 0x0100: 0x0100 & 0xFF00 = 0x0100."),
        mk(bin("|", var("wff"), lit(0x0100, "int")),
           "Byte glue: 0x00FF | 0x0100 = 0x01FF."),
        mk(bin(">>", var("wffff"), lit(15, "int")),
           "Top bit extract: 0xFFFF >> 15 = 1."),
        # parameterised bitwise block (complements/masks/byte ops/widths)
        mk(un("~", var("w0100")), "Complement: ~0x0100 = -257 (int)."),
        mk(un("~", var("wabcd")), "Complement: ~0xABCD = -43982 (int)."),
        mk(un("~", var("sff")), "Complement: ~(-1) = 0 (int)."),
        mk(un("~", var("wff")), "Complement: ~0x00FF = -256 (int)."),
        mk(un("~", var("s7f")), "Complement: ~127 = -128 (int)."),
        mk(bin("&", var("wabcd"), lit(0x0F0F, "unsigned int")),
           "Nibble mask: 0xABCD & 0x0F0F = 0x0B0D."),
        mk(bin("&", var("wffff"), lit(0x5555, "unsigned int")),
           "Alternating sparse mask: 0xFFFF & 0x5555 = 0x5555."),
        mk(bin("&", var("wffff"), lit(0xAAAA, "unsigned int")),
           "Alternating sparse mask: 0xFFFF & 0xAAAA = 0xAAAA."),
        mk(bin("|", var("wabcd"), lit(1, "int")),
           "OR with set bit: 0xABCD | 1 = 0xABCD."),
        mk(bin("^", var("wffff"), var("w0100")),
           "XOR: 0xFFFF ^ 0x0100 = 0xFEFF."),
        mk(bin("^", var("wabcd"), var("wff")),
           "XOR low byte: 0xABCD ^ 0x00FF = 0xAB32."),
        mk(bin("^", var("w0100"), var("w0100")), "XOR self: 0."),
        mk(bin(">>", var("wffff"), lit(7, "int")),
           "Right shift count 7: 0xFFFF >> 7 = 511."),
        mk(bin(">>", var("wabcd"), lit(12, "int")),
           "Nibble extract: 0xABCD >> 12 = 0xA."),
        mk(bin(">>", var("wabcd"), lit(4, "int")),
           "Nibble shift: 0xABCD >> 4 = 0xABC."),
        mk(bin("<<", var("w01"), lit(12, "int")),
           "Left shift: 1 << 12 = 0x1000."),
        mk(bin("<<", var("wff"), lit(4, "int")),
           "Left shift: 0x00FF << 4 = 0x0FF0."),
        mk(bin("<<", var("w0100"), lit(4, "int")),
           "Left shift: 0x0100 << 4 = 0x1000."),
        mk(cast("uint8_t", bin(">>", var("wabcd"), lit(8, "int"))),
           "Explicit width after shift: (uint8_t)(0xABCD >> 8) = 0xAB."),
        mk(cast("uint32_t", bin("&", var("wabcd"), lit(255, "int"))),
           "Widened mask result: (uint32_t)(0xABCD & 0xFF) = 0xCD."),
        mk(bin("&", bin(">>", var("wabcd"), lit(4, "int")),
                lit(0xFFF, "unsigned int")),
           "Shift then mask: (0xABCD >> 4) & 0xFFF = 0xABC."),
        mk(bin("|", bin("<<", var("wabcd"), lit(4, "int")), lit(0xF, "int")),
           "Shift then OR: (0xABCD << 4) | 0xF = 0xBCDF (mod 2^16)."),
    ]
    return c


def b_shifts():
    """Shifts: counts 0, 1, 7, 8, width-1 and exclusion validation
    (plan boundaries)."""
    c = []
    for k in (0, 1, 7, 8, 15):
        c.append(mk(bin("<<", cast("uint16_t", lit(1, "int")), lit(k, "int")),
                    "Shift count %d on u16 1 (promoted unsigned int)." % k))
    for k in (0, 1, 7, 8):
        c.append(mk(bin(">>", var("wffff"), lit(k, "int")),
                    "Right shift count %d on 0xFFFF." % k))
    c += [
        mk(bin("<<", cast("uint16_t", lit(1, "int")), lit(15, "int")),
           "Count width-1 (15): 1 << 15 = 32768 (unsigned int)."),
        mk(bin(">>", var("wabcd"), lit(15, "int")),
           "Count width-1 right: 0xABCD >> 15 = 0."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(31, "int")),
           "Count width-1 (31) on uint32: 2^31."),
        mk(bin(">>", var("lu32max"), lit(31, "int")),
           "uint32 max >> 31 = 1."),
        mk(bin("<<", var("vsh1"), lit(12, "int")),
           "u8 promotes to int first: 1 << 12 = 4096 (S4 pattern, distinct "
           "count)."),
        mk(bin("<<", cast("int16_t", lit(1, "int")), lit(14, "int")),
           "Signed left shift in range: 1 << 14 = 16384 (int16)."),
        mk(bin("<<", cast("int16_t", var("w7fff")), lit(0, "int")),
           "Signed left shift count 0: 32767 << 0 = 32767."),
        mk(bin(">>", cast("uint8_t", var("bff")), lit(4, "int")),
           "u8 promote >> 4: 255 >> 4 = 15 (int)."),
        # parameterised shift block (counts / widths / promotions)
        mk(bin("<<", var("wffff"), lit(1, "int")),
           "Shift wrap: 0xFFFF << 1 = 0xFFFE (unsigned int mod 2^16)."),
        mk(bin("<<", var("wffff"), lit(7, "int")),
           "Left shift: 0xFFFF << 7 = 0xFF80 (mod 2^16)."),
        mk(bin("<<", var("wffff"), lit(15, "int")),
           "Left shift count width-1: 0xFFFF << 15 = 0x8000."),
        mk(bin("<<", var("wabcd"), lit(1, "int")),
           "Left shift: 0xABCD << 1 = 0x579A (mod 2^16)."),
        mk(bin("<<", var("wabcd"), lit(7, "int")),
           "Left shift: 0xABCD << 7 = 0xE680 (mod 2^16)."),
        mk(bin("<<", var("wabcd"), lit(15, "int")),
           "Odd value << 15: 0xABCD << 15 = 0x8000."),
        mk(bin(">>", var("wffff"), lit(12, "int")),
           "Right shift: 0xFFFF >> 12 = 0xF."),
        mk(bin(">>", var("wabcd"), lit(1, "int")),
           "Right shift: 0xABCD >> 1 = 0x55E6."),
        mk(bin(">>", var("wabcd"), lit(7, "int")),
           "Right shift: 0xABCD >> 7 = 343."),
        mk(bin("<<", var("bff"), lit(4, "int")),
           "u8 promoted << 4: 255 << 4 = 4080 (int, in range)."),
        mk(bin("<<", var("s7f"), lit(7, "int")),
           "signed char promoted << 7: 127 << 7 = 16256 (int, in range)."),
        mk(bin("<<", var("s7f"), lit(8, "int")),
           "signed char promoted << 8: 127 << 8 = 32512 (int, in range)."),
        mk(bin("<<", lit(50, "int"), lit(9, "int")),
           "Signed left in range: 50 << 9 = 25600 (int16)."),
        mk(bin(">>", var("lu32max"), lit(16, "int")),
           "uint32 >> 16: 65535."),
        mk(bin("<<", lit(1, "int"), lit(13, "int")),
           "Signed left: 1 << 13 = 8192 (int16)."),
    ]
    # M9.3a-ii widening (+8 executed; appended — stage-150 prefix frozen)
    c += [
        mk(bin("<<", var("wff"), lit(12, "int")),
           "Left shift count 12: 0x00FF << 12 = 0xF000 (mod 2^16)."),
        mk(bin("<<", var("w0100"), lit(8, "int")),
           "Left shift full wrap: 0x0100 << 8 = 0x10000 mod 2^16 = 0."),
        mk(bin("<<", var("wabcd"), lit(8, "int")),
           "Left shift count 8: 0xABCD << 8 = 0xCD00 (mod 2^16)."),
        mk(bin(">>", var("wabcd"), lit(0, "int")),
           "Right shift count 0: 0xABCD >> 0 = 0xABCD."),
        mk(bin(">>", var("lu32max"), lit(0, "int")),
           "uint32 >> 0: 4294967295 (count 0 boundary, 32-bit)."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(16, "int")),
           "uint32 << 16 = 65536 (count 16 VALID at promoted width 32 "
           "— the S5 exclusion pair at width 32)."),
        mk(bin(">>", var("q32"), lit(32, "int")),
           "64-bit >> 32: 2^32 >> 32 = 1 (count < promoted width 64)."),
        mk(bin("<<", cast("int16_t", lit(20000, "int")), lit(0, "int")),
           "Signed left count 0: 20000 << 0 = 20000 (int16, in range)."),
    ]
    c += [
        excl(bin("<<", cast("uint16_t", lit(1, "int")), lit(16, "int")),
             "Shift count 16 >= promoted width 16 (S5 class).",
             "Reject", "count >= width"),
        excl(bin(">>", lit(1, "int"), un("-", lit(1, "int"))),
             "Negative shift count excluded (Shifts rule).",
             "Reject", "negative count"),
        excl(bin("<<", cast("int16_t", lit(20000, "int")), lit(1, "int")),
             "Signed left shift result unrepresentable (40000 in int16).",
             "Reject", "signed left overflow"),
        excl(bin(">>", cast("int16_t", un("-", lit(1, "int"))), lit(1, "int")),
             "Negative signed right shift (LD2 class).",
             "impl-defined", "negative signed >> (LD2 class)"),
        excl(bin("<<", cast("uint8_t", lit(1, "int")), lit(16, "int")),
             "u8 promotes to int (16-bit): count 16 >= 16 excluded.",
             "Reject", "count >= promoted width"),
        excl(bin("<<", cast("uint16_t", lit(1, "int")), lit(31, "int")),
             "Count 31 on promoted 16-bit unsigned (width 16) excluded.",
             "Reject", "count >= width"),
    ]
    return c


def b_ptrs():
    """Pointers: array offsets, one-past equality, const qualification,
    callback tables (plan boundaries)."""
    c = []
    c += [
        mk(cast("uint16_t", ptrsub(addr("varr", lit(5, "int")),
                                   addr("varr", lit(0, "int")))),
           "Offset within one live array: &varr[5] - varr = 5."),
        mk(cast("uint16_t", ptrsub(addr("m2", lit(6, "int")),
                                   addr("m2", lit(0, "int")))),
           "One-past offset: &m2[6] - m2 = 6 (one-past VALID for pointers)."),
        mk(cast("uint16_t", ptrsub(addr("varr2", lit(4, "int")),
                                   addr("varr2", lit(0, "int")))),
           "One-past offset on designated array: 4."),
        mk(bin("==", addr("m2", lit(6, "int")), addr("m2", lit(6, "int"))),
           "One-past equality: m2+6 == &m2[6] -> 1 (A3 pattern, distinct "
           "array)."),
        mk(bin("!=", addr("varr", lit(0, "int")), addr("varr", lit(1, "int"))),
           "Pointer inequality: varr != varr+1 -> 1."),
        mk(bin("==", var("wptr"), nulllit()),
           "BSS pointer null test: wptr (uninitialised -> NULL) == NULL -> 1."),
        mk(bin("!=", var("wptr"), nulllit()),
           "BSS pointer != NULL -> 0."),
        mk(bin("==", addr("carr", lit(0, "int")), addr("carr", lit(0, "int"))),
           "Const-qualified array address equality -> 1 (const does not "
           "change value semantics)."),
        mk(bin("+", idx("carr", lit(0, "int")), idx("carr", lit(1, "int"))),
           "Const array element arithmetic: 7 + 8 = 15."),
        mk(cast("uint16_t", ptrsub(addr("strlit", lit(3, "int")),
                                   addr("strlit", lit(0, "int")))),
           "Char array one-past offset: 3."),
    ]
    # parameterised offset pairs (distinct logical checks)
    for arr, i in (("varr", 1), ("varr", 2), ("varr", 4), ("m2", 1),
                   ("m2", 3), ("m2", 5), ("varr2", 1), ("varr2", 3)):
        c.append(mk(cast("uint16_t",
                         ptrsub(addr(arr, lit(i, "int")),
                                addr(arr, lit(0, "int")))),
                    "Offset &%s[%d] - %s = %d." % (arr, i, arr, i)))
    c += [
        mk(bin("==", fpaddr("pick"), fpaddr("pick")),
           "Function designator equality: pick == pick -> 1."),
        mk(bin("!=", fpaddr("pick"), fpaddr("f22")),
           "Distinct function designators: pick != f22 -> 1."),
    ]
    # parameterised pointer block (offsets, one-past, null, const, fp)
    c += [
        mk(cast("uint16_t", ptrsub(addr("varr", lit(1, "int")),
                                   addr("varr", lit(3, "int")))),
           "Negative ptrdiff cast: &varr[1] - &varr[3] = -2 -> u16 65534."),
        mk(cast("uint16_t", ptrsub(addr("m2", lit(2, "int")),
                                   addr("m2", lit(6, "int")))),
           "Negative ptrdiff cast: &m2[2] - &m2[6] = -4 -> u16 65532."),
        mk(cast("uint16_t", ptrsub(addr("varr", lit(5, "int")),
                                   addr("varr", lit(1, "int")))),
           "Interior offset difference: &varr[5] - &varr[1] = 4."),
        mk(cast("uint16_t", ptrsub(addr("m2", lit(6, "int")),
                                   addr("m2", lit(2, "int")))),
           "Interior offset difference: &m2[6] - &m2[2] = 4."),
        mk(cast("uint16_t", ptrsub(addr("varr2", lit(4, "int")),
                                   addr("varr2", lit(1, "int")))),
           "Interior offset difference: &varr2[4] - &varr2[1] = 3."),
        mk(cast("uint16_t", ptrsub(addr("strlit", lit(3, "int")),
                                   addr("strlit", lit(1, "int")))),
           "Char array interior difference: &strlit[3] - &strlit[1] = 2."),
        mk(cast("uint16_t", ptrsub(addr("varr", lit(4, "int")),
                                   addr("varr", lit(2, "int")))),
           "Interior offset difference: &varr[4] - &varr[2] = 2."),
        mk(cast("uint16_t", ptrsub(addr("carr", lit(2, "int")),
                                   addr("carr", lit(0, "int")))),
           "Const array offset: &carr[2] - carr = 2 (const qualification "
           "does not change pointer arithmetic)."),
        mk(bin("==", addr("varr2", lit(4, "int")), addr("varr2", lit(4, "int"))),
           "One-past equality on designated array: varr2+4 == &varr2[4]."),
        mk(bin("==", addr("strlit", lit(3, "int")), addr("strlit", lit(3, "int"))),
           "One-past equality on char array: strlit+3 == &strlit[3]."),
        mk(bin("!=", addr("m2", lit(1, "int")), addr("m2", lit(2, "int"))),
           "Distinct in-array pointers: &m2[1] != &m2[2] -> 1."),
        mk(bin("==", addr("m2", lit(1, "int")), addr("m2", lit(2, "int"))),
           "Distinct in-array pointers (==): -> 0."),
        mk(bin("!=", var("wptr"), addr("varr", lit(0, "int"))),
           "BSS null pointer vs object address: != -> 1 (equality valid "
           "across objects)."),
        mk(cast("uint16_t", ptrsub(addr("strlit", lit(1, "int")),
                                   addr("strlit", lit(0, "int")))),
           "Char array offset: &strlit[1] - strlit = 1."),
        mk(ptrsub(addr("varr", lit(2, "int")), addr("varr", lit(5, "int"))),
           "Negative ptrdiff (no cast): &varr[2] - &varr[5] = -3."),
        mk(cast("uint16_t", ptrsub(addr("varr", lit(2, "int")),
                                   addr("varr", lit(5, "int")))),
           "Negative ptrdiff cast: -3 -> u16 65533."),
        mk(bin("==", fpaddr("f33"), fpaddr("f33")),
           "Designator equality (f33) -> 1."),
        mk(bin("!=", fpaddr("pick"), fpaddr("f33")),
           "Distinct designators (pick != f33) -> 1."),
        mk(callfp(["fpaddr", "f33"], []),
           "Indirect call via designator: f33() = 33."),
        mk(ptrsub(addr("varr", lit(0, "int")), addr("varr", lit(3, "int"))),
           "Reverse interior difference: &varr[0] - &varr[3] = -3."),
        mk(cast("uint16_t", ptrsub(addr("m2", lit(4, "int")),
                                   addr("m2", lit(0, "int")))),
           "2-D array offset: &m2[4] - m2 = 4."),
        mk(cast("uint16_t", ptrsub(addr("varr2", lit(2, "int")),
                                   addr("varr2", lit(0, "int")))),
           "Designated array offset: &varr2[2] - varr2 = 2."),
        mk(bin("==", addr("carr", lit(3, "int")), addr("carr", lit(3, "int"))),
           "Const array one-past equality -> 1."),
        mk(cast("uint16_t", ptrsub(addr("carr", lit(3, "int")),
                                   addr("carr", lit(0, "int")))),
           "Const array one-past offset: 3."),
        mk(bin("!=", addr("varr", lit(0, "int")), addr("m2", lit(0, "int"))),
           "Different-object pointer inequality -> 1 (equality/inequality "
           "only; relational out of scope)."),
        mk(cast("uint16_t", ptrsub(addr("strlit", lit(2, "int")),
                                   addr("strlit", lit(0, "int")))),
           "Char array offset: &strlit[2] - strlit = 2."),
    ]
    # M9.3a-ii widening (+4 executed; appended — stage-150 prefix frozen)
    c += [
        mk(cast("uint16_t", ptrsub(addr("varr", lit(3, "int")),
                                   addr("varr", lit(0, "int")))),
           "Interior offset: &varr[3] - &varr[0] = 3 (cast u16)."),
        mk(cast("uint16_t", ptrsub(addr("m2", lit(4, "int")),
                                   addr("m2", lit(1, "int")))),
           "Interior offset: &m2[4] - &m2[1] = 3 (cast u16)."),
        mk(cast("uint16_t", ptrsub(addr("strlit", lit(2, "int")),
                                   addr("strlit", lit(2, "int")))),
           "Self-address difference: &strlit[2] - &strlit[2] = 0."),
        mk(bin("!=", addr("varr", lit(0, "int")), addr("varr", lit(6, "int"))),
           "In-array vs one-past pointer: &varr[0] != &varr[6] -> 1."),
    ]
    c += [
        excl(ptrsub(addr("varr", lit(0, "int")), addr("m2", lit(0, "int"))),
             "Pointer difference across different objects excluded "
             "(Addresses rule: one live array).",
             "Reject", "cross-object ptrdiff"),
        excl(addr("varr", lit(7, "int")),
             "Pointer index outside [0, len] excluded (varr has 6).",
             "Reject", "index out of one-past range"),
    ]
    return c


def b_arrays():
    """Arrays: rows crossing pages, multidimensional indexing, strings
    (plan boundaries; flexible members NOT exercised — unsupported by the
    profile, recorded as out of scope)."""
    c = []
    c += [
        mk(idx("m2", lit(0, "int")), "2-D row 0 col 0 (flat index 0): 10."),
        mk(idx("m2", lit(5, "int")), "2-D row 1 col 2 (flat index 5): 60."),
        mk(idx("m2", lit(3, "int")), "2-D row 1 col 0 (flat index 3): 40."),
        mk(bin("+", idx("m2", lit(0, "int")), idx("m2", lit(5, "int"))),
           "2-D elements: m2[0][0] + m2[1][2] = 10 + 60 = 70."),
        mk(bin("*", idx("m2", lit(2, "int")), idx("m2", lit(2, "int"))),
           "2-D square: 30 * 30 = 900."),
        mk(idx("strlit", lit(0, "int")),
           "String element 'A' = 65 (plain char UNSIGNED on target)."),
        mk(idx("strlit", lit(2, "int")), "String element 'C' = 67."),
        mk(bin("+", idx("strlit", lit(0, "int")), idx("strlit", lit(1, "int"))),
           "String chars: 'A' + 'B' = 131 (unsigned char promotion)."),
        mk(idx("varr2", lit(1, "int")),
           "Designated-initialiser array: varr2[1] = 9."),
        mk(idx("varr2", lit(0, "int")),
           "Designated partial init: unspecified elements are 0."),
        mk(bin("+", idx("varr", lit(0, "int")), idx("varr", lit(5, "int"))),
           "Frozen array element arithmetic: 10 + 60 = 70 (distinct index "
           "pair from A1)."),
        mk(idx("carr", lit(2, "int")), "Const array element: 9."),
    ]
    # row/page note + more flat indexing (distinct checks)
    for i in (1, 2, 4):
        c.append(mk(idx("m2", lit(i, "int")),
                    "2-D flat index %d (row placement across pages is the "
                    "linker's; value semantics unaffected)." % i))
    for i in (1, 2, 3):
        c.append(mk(idx("varr2", lit(i, "int")),
                    "Designated array element [%d]." % i))
    c += [
        mk(bin("-", idx("strlit", lit(2, "int")), idx("strlit", lit(1, "int"))),
           "String char difference: 'C' - 'B' = 1."),
        mk(bin("<", idx("strlit", lit(0, "int")), idx("strlit", lit(2, "int"))),
           "String char comparison: 'A' < 'C' -> 1."),
    ]
    # M9.3a-ii widening (+20 executed; appended — stage-150 prefix frozen)
    c += [
        mk(idx("varr", lit(1, "int")), "Frozen array element [1] = 20."),
        mk(idx("varr", lit(2, "int")), "Frozen array element [2] = 30."),
        mk(idx("varr", lit(4, "int")), "Frozen array element [4] = 50."),
        mk(bin("+", idx("varr", lit(0, "int")), idx("varr", lit(1, "int"))),
           "Frozen array pair sum: 10 + 20 = 30."),
        mk(bin("*", idx("varr", lit(2, "int")), idx("varr", lit(3, "int"))),
           "Frozen array pair product: 30 * 40 = 1200."),
        mk(bin("+", idx("m2", lit(0, "int")), idx("m2", lit(1, "int"))),
           "2-D pair sum: 10 + 20 = 30."),
        mk(bin("*", idx("m2", lit(2, "int")), idx("m2", lit(3, "int"))),
           "2-D pair product: 30 * 40 = 1200."),
        mk(bin("-", idx("m2", lit(4, "int")), idx("m2", lit(5, "int"))),
           "2-D pair difference: 50 - 60 = -10 (int)."),
        mk(bin("==", idx("m2", lit(1, "int")), idx("m2", lit(2, "int"))),
           "2-D element equality: 20 == 30 -> 0."),
        mk(bin("<", idx("m2", lit(0, "int")), idx("m2", lit(5, "int"))),
           "2-D element comparison: 10 < 60 -> 1."),
        mk(bin("/", idx("m2", lit(5, "int")), idx("m2", lit(0, "int"))),
           "2-D valid division: 60 / 10 = 6 (unsigned int)."),
        mk(bin("%", idx("m2", lit(5, "int")), idx("m2", lit(2, "int"))),
           "2-D valid modulo: 60 % 30 = 0."),
        mk(bin("+", idx("m2", lit(3, "int")), idx("m2", lit(2, "int"))),
           "2-D pair sum: 40 + 30 = 70."),
        mk(bin("*", idx("m2", lit(4, "int")), idx("m2", lit(0, "int"))),
           "2-D pair product: 50 * 10 = 500."),
        mk(bin("+", idx("m2", lit(1, "int")), idx("m2", lit(3, "int"))),
           "2-D pair sum: 20 + 40 = 60."),
        mk(bin("*", idx("strlit", lit(0, "int")), idx("strlit", lit(2, "int"))),
           "String char product: 'A' * 'C' = 65 * 67 = 4355 (int)."),
        mk(bin("+", idx("strlit", lit(1, "int")), idx("strlit", lit(2, "int"))),
           "String char sum: 'B' + 'C' = 66 + 67 = 133."),
        mk(bin("==", idx("strlit", lit(0, "int")), idx("strlit", lit(1, "int"))),
           "String char equality: 'A' == 'B' -> 0."),
        mk(bin("<", idx("strlit", lit(1, "int")), idx("strlit", lit(2, "int"))),
           "String char comparison: 'B' < 'C' -> 1."),
        mk(bin("+", idx("carr", lit(0, "int")), idx("carr", lit(1, "int"))),
           "Const array pair sum: 7 + 8 = 15."),
    ]
    return c


def b_structs():
    """Structures/unions: nested fields, initialisation, by-value calls and
    return, packed offsets (plan boundaries; measured ABI facts)."""
    c = [
        mk(sizeof("struct_P"),
           "Layout: measured packed size struct_P = 3 (abi.c probe)."),
        mk(sizeof("struct_N"),
           "Layout: measured packed size struct_N = 5 (nested, abi.c probe)."),
        mk(sizeof("union_U"),
           "Layout: measured union size = 2 (abi.c probe)."),
        mk(offset("struct_P", "b"),
           "Layout: measured packed offset P.b@1 (abi.c probe)."),
        mk(offset("struct_N", "c"),
           "Layout: measured packed offset N.c@3 (nested p@0 size 3)."),
        mk(offset("struct_P", "a"), "Layout: measured P.a@0."),
        mk(["comma",
            assign("vobs", lit(0, "int")),
            sfield(sref("sp"), "b")],
           "Struct field read: sp.b = 515 (stmts write sp; evaluator "
           "structs mirror).",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(["comma",
            assign("vobs", lit(0, "int")),
            sfield(sref("sn"), "c")],
           "Nested struct field: sn.c = 7.",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
        mk(["comma",
            assign("vobs", lit(0, "int")),
            sfield(sfield(sref("sn"), "p"), "b")],
           "Nested struct field path: sn.p.b = 300.",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
        mk(call("byvalp", [structval("struct_P", {"a": 1, "b": 515})]),
           "Struct by-value call: byvalp({1, 515}) = 516 (compound "
           "literal + packed ABI)."),
        mk(sfield(call("retP", []), "a"),
           "Struct by-value return: retP().a = 9."),
        mk(sfield(call("retP", []), "b"),
           "Struct by-value return: retP().b = 100."),
        mk(call("byvalN", [structval("struct_N",
                                     {"p": {"a": 2, "b": 300}, "c": 7})]),
           "Nested struct by-value call: byvalN reads .p.b = 300."),
        mk(["comma", unwrite("su", "u", lit(0x4142, "unsigned int")),
            unread("su", "u")],
           "Union round-trip: su.u = 0x4142 read back (same-member only; "
           "cross-member punning out of scope).",
           stmts=["su.u = 0x4142;"], form="raw", final_c="su.u"),
        mk(unread("su", "u"),
           "Union BSS initial read: su.u = 0 (reset stmt — earlier cases "
           "in this group write su.u; C statics persist).",
           stmts=["su.u = 0;"]),
    ]
    # more field/sizeof combos (distinct checks)
    c += [
        mk(["comma", assign("vobs", lit(0, "int")),
            sfield(sfield(sref("sn"), "p"), "a")],
           "Nested field path: sn.p.a = 2.",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
        mk(call("byvalp", [structval("struct_P", {"a": 255, "b": 65535})]),
           "By-value boundary fields: 255 + 65535 as u16... int sum 65790 "
           "cast u16 = 254."),
        mk(call("byvalp", [structval("struct_P", {"a": 0, "b": 0})]),
           "By-value zero fields: 0."),
        mk(sfield(call("retP", []), "b"),
           "Return struct field b (repeat path, distinct from .a)."),
        mk(sizeof("struct_BF2"), "Layout: measured BF2 size 1."),
        mk(sizeof("struct_BF3"), "Layout: measured BF3 size 2."),
        mk(sizeof("struct_BF4"), "Layout: measured BF4 size 1 (zero-width "
           "separator does not add a byte)."),
        mk(offset("struct_S", "c"),
           "Frozen layout fact: struct_S.c@3 (L2 pattern, distinct field)."),
        mk(offset("struct_S", "d"), "Frozen layout fact: struct_S.d@7."),
        mk(offset("struct_P", "b"), "Packed offset repeat check: P.b@1."),
    ]
    # M9.3a-ii widening (+25 executed; appended — stage-150 prefix frozen)
    c += [
        mk(sizeof("struct_S"), "Layout: measured packed size struct_S = 8."),
        mk(offset("struct_S", "a"), "Layout: measured packed offset S.a@0."),
        mk(offset("struct_S", "b"), "Layout: measured packed offset S.b@1."),
        mk(offset("struct_N", "p"), "Layout: nested offset N.p@0."),
        mk(call("byvalp", [structval("struct_P", {"a": 3, "b": 4})]),
           "By-value small fields: 3 + 4 = 7."),
        mk(call("byvalp", [structval("struct_P", {"a": 0, "b": 65535})]),
           "By-value unsigned pair: 0 + 65535 as unsigned int = 65535."),
        mk(call("byvalp", [structval("struct_P", {"a": 128, "b": 384})]),
           "By-value boundary fields: 128 + 384 = 512."),
        mk(call("byvalp", [structval("struct_P", {"a": 255, "b": 1})]),
           "By-value carry pair: 255 + 1 = 256."),
        mk(call("byvalp", [structval("struct_P", {"a": 1, "b": 1})]),
           "By-value minimal pair: 1 + 1 = 2."),
        mk(call("byvalN", [structval("struct_N",
                                     {"p": {"a": 5, "b": 7}, "c": 9})]),
           "Nested by-value distinct fields: reads .p.b = 7."),
        mk(call("byvalN", [structval("struct_N",
                                     {"p": {"a": 0, "b": 0}, "c": 0})]),
           "Nested by-value zero fields: 0."),
        mk(bin("+", sfield(call("retP", []), "a"), sfield(call("retP", []),
                                                         "b")),
           "Two by-value returns summed: 9 + 100 = 109."),
        mk(bin("*", sfield(call("retP", []), "a"), lit(2, "int")),
           "Returned field multiply: 9 * 2 = 18."),
        mk(bin("-", sfield(call("retP", []), "b"), sfield(call("retP", []),
                                                          "a")),
           "Returned field difference: 100 - 9 = 91."),
        mk(["comma", unwrite("su", "u", lit(0xABCD, "unsigned int")),
            unread("su", "u")],
           "Union round-trip 0xABCD (distinct value; same-member only).",
           stmts=["su.u = 0xABCD;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x8000, "unsigned int")),
            unread("su", "u")],
           "Union round-trip 0x8000 (sign-bit pattern, unsigned member).",
           stmts=["su.u = 0x8000;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(1, "int")), unread("su", "u")],
           "Union round-trip minimal value 1.",
           stmts=["su.u = 1;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x4141, "unsigned int")),
            unread("su", "u")],
           "Union round-trip 0x4141 (distinct value).",
           stmts=["su.u = 0x4141;"], form="raw", final_c="su.u"),
        mk(["comma", assign("vobs", lit(0, "int")),
            sfield(sref("sp"), "a")],
           "Struct field read sp.a = 1 (stmts mirror STRUCTS_V2).",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(call("byvalp", [structval("struct_P", {"a": 127, "b": 128})]),
           "By-value 7F/80 pair: 127 + 128 = 255."),
        mk(call("byvalN", [structval("struct_N",
                                     {"p": {"a": 255, "b": 255},
                                      "c": 65535})]),
           "Nested by-value max byte fields: reads .p.b = 255."),
        mk(bin("==", sfield(call("retP", []), "a"), lit(9, "int")),
           "Returned field equality: retP().a == 9 -> 1."),
        mk(["comma", assign("vobs", lit(0, "int")),
            bin("+", sfield(sref("sp"), "a"), sfield(sref("sp"), "b"))],
           "Static struct pair sum: sp.a + sp.b = 1 + 515 = 516 "
           "(statics path, distinct from by-value literal).",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(bin("+", sfield(sfield(sref("sn"), "p"), "a"),
               sfield(sref("sn"), "c")),
           "Nested path sum: sn.p.a + sn.c = 2 + 7 = 9."),
        mk(bin("*", sfield(sref("sn"), "c"),
               sfield(sfield(sref("sn"), "p"), "b")),
           "Nested path product: sn.c * sn.p.b = 7 * 300 = 2100."),
    ]
    return c


def b_bitfields():
    """Bitfields: fields across byte boundaries, neighbour preservation,
    signedness and zero-width separators (plan boundaries; measured)."""
    bf2w = ["bf2.x = -1;", "bf2.y = 15;"]
    bf3w = ["bf3.hi = 0xAB;", "bf3.lo = 0xCD;"]
    bf4w = ["bf4.b = 12;"]
    bf1w = ["bf.a = 3;", "bf.b = 17;"]
    cv2 = {"bf2x": "bf2.x", "bf2y": "bf2.y"}
    cv3 = {"bf3hi": "bf3.hi", "bf3lo": "bf3.lo"}
    cv4 = {"bf4b": "bf4.b"}
    cv1 = {"bf1a": "bf.a", "bf1b": "bf.b"}
    c = [
        mk(bin("*", var("bf1a"), lit(32, "int")), "Neighbor write: bf.a * 32.",
           stmts=bf1w, cvar=cv1),
        mk(bin("+", bin("*", var("bf1a"), lit(32, "int")), var("bf1b")),
           "Neighbor preservation: a=3, b=17 share byte 0: 3*32+17 = 113.",
           stmts=bf1w, cvar=cv1),
        mk(var("bf1b"), "Neighbour b unchanged by a write: 17.",
           stmts=bf1w, cvar=cv1),
        mk(bin("*", var("bf2x"), lit(16, "int")),
           "Signedness: int8_t x:4 = -1 (sign-extended): -1 * 16.",
           stmts=bf2w, cvar=cv2),
        mk(bin("+", bin("*", var("bf2x"), lit(16, "int")), var("bf2y")),
           "Signed+unsigned neighbours: -1*16 + 15 = -1 (measured probe "
           "R=FFFF).", stmts=bf2w, cvar=cv2),
        mk(var("bf2y"), "Unsigned y:4 neighbour preserved: 15.",
           stmts=bf2w, cvar=cv2),
        mk(bin("<", var("bf2x"), lit(0, "int")),
           "Signed bitfield comparison: -1 < 0 -> 1.", stmts=bf2w, cvar=cv2),
        mk(bin("*", var("bf3hi"), lit(256, "int")),
           "Across-byte: hi:8 = 0xAB in a u16: hi * 256.", stmts=bf3w,
           cvar=cv3),
        mk(bin("+", bin("*", var("bf3hi"), lit(256, "int")), var("bf3lo")),
           "Across-byte u16: 0xAB * 256 + 0xCD = 0xABCD (measured probe "
           "S=ABCD).", stmts=bf3w, cvar=cv3),
        mk(var("bf3lo"), "lo:8 neighbour: 0xCD = 205.", stmts=bf3w, cvar=cv3),
        mk(bin("-", var("bf3hi"), var("bf3lo")),
           "Signed promotion of bitfield reads: 171 - 205 = -34 (int).",
           stmts=bf3w, cvar=cv3),
        mk(var("bf4b"), "Zero-width separator: b:4 = 12 (measured probe "
           "T=000C).", stmts=bf4w, cvar=cv4),
        mk(bin("<", var("bf4b"), lit(16, "int")),
           "Zero-width separator field in range: 12 < 16 -> 1.",
           stmts=bf4w, cvar=cv4),
        mk(bin("*", var("bf2x"), var("bf2y")),
           "Neighbour multiply: -1 * 15 = -15 (int).", stmts=bf2w, cvar=cv2),
    ]
    c += [
        mk(bin("+", var("bf1a"), var("bf1b")), "Neighbour sum: 3 + 17 = 20.",
           stmts=bf1w, cvar=cv1),
        mk(bin("*", var("bf3lo"), lit(2, "int")), "lo * 2 = 410.",
           stmts=bf3w, cvar=cv3),
        mk(var("bf2x"), "Signed bitfield read: -1.", stmts=bf2w, cvar=cv2),
        mk(bin(">>", var("bf3hi"), lit(4, "int")), "hi >> 4 = 0xA = 10.",
           stmts=bf3w, cvar=cv3),
        mk(bin("&", var("bf4b"), lit(8, "int")), "b & 8 = 8.",
           stmts=bf4w, cvar=cv4),
        mk(bin("+", var("bf1b"), lit(1, "int")), "b + 1 = 18.",
           stmts=bf1w, cvar=cv1),
        mk(bin("^", var("bf3hi"), var("bf3lo")),
           "hi ^ lo = 0xAB ^ 0xCD = 0x66 = 102.", stmts=bf3w, cvar=cv3),
    ]
    # M9.3a-ii widening (+19 executed; appended — stage-150 prefix frozen)
    c += [
        mk(bin("*", var("bf1b"), lit(3, "int")), "b * 3 = 51.",
           stmts=bf1w, cvar=cv1),
        mk(bin("*", var("bf1a"), lit(8, "int")), "a * 8 = 24.",
           stmts=bf1w, cvar=cv1),
        mk(bin("^", var("bf1a"), var("bf1b")), "a ^ b = 3 ^ 17 = 18.",
           stmts=bf1w, cvar=cv1),
        mk(bin("<<", var("bf1a"), lit(2, "int")), "a << 2 = 12.",
           stmts=bf1w, cvar=cv1),
        mk(bin("-", var("bf1b"), var("bf1a")), "b - a = 14.",
           stmts=bf1w, cvar=cv1),
        mk(bin("|", var("bf1a"), var("bf1b")), "a | b = 3 | 17 = 19.",
           stmts=bf1w, cvar=cv1),
        mk(bin("+", var("bf2x"), var("bf2y")), "x + y = -1 + 15 = 14.",
           stmts=bf2w, cvar=cv2),
        mk(bin("*", var("bf2y"), lit(8, "int")), "y * 8 = 120.",
           stmts=bf2w, cvar=cv2),
        mk(bin("&", var("bf2x"), var("bf2y")), "x & y = -1 & 15 = 15.",
           stmts=bf2w, cvar=cv2),
        mk(bin("+", var("bf2y"), lit(1, "int")), "y + 1 = 16.",
           stmts=bf2w, cvar=cv2),
        mk(bin("*", var("bf2x"), lit(2, "int")), "x * 2 = -2.",
           stmts=bf2w, cvar=cv2),
        mk(bin("+", var("bf3hi"), var("bf3lo")), "hi + lo = 171 + 205 = 376.",
           stmts=bf3w, cvar=cv3),
        mk(bin("*", var("bf3hi"), lit(2, "int")), "hi * 2 = 342.",
           stmts=bf3w, cvar=cv3),
        mk(bin("&", var("bf3lo"), lit(240, "int")), "lo & 0xF0 = 0xC0 = 192.",
           stmts=bf3w, cvar=cv3),
        mk(bin(">>", var("bf3lo"), lit(4, "int")), "lo >> 4 = 0xC = 12.",
           stmts=bf3w, cvar=cv3),
        mk(bin("<", var("bf3hi"), var("bf3lo")), "hi < lo -> 1.",
           stmts=bf3w, cvar=cv3),
        mk(bin("*", var("bf4b"), lit(4, "int")), "b * 4 = 48.",
           stmts=bf4w, cvar=cv4),
        mk(bin("+", var("bf4b"), var("bf4b")), "b + b = 24.",
           stmts=bf4w, cvar=cv4),
        mk(bin("^", var("bf4b"), lit(15, "int")), "b ^ 0xF = 12 ^ 15 = 3.",
           stmts=bf4w, cvar=cv4),
    ]
    return c


def b_fptrs():
    """Function pointers: indirect calls, callbacks, tables (plan
    boundaries; mixed-TU coverage is M9.3b — recorded, not claimed)."""
    c = [
        mk(callfp(["fpaddr", "pick"], []),
           "Function-pointer call: pick() = 42 (A4 pattern)."),
        mk(callfp(idx("fptab", lit(0, "int")), []),
           "Table indirect call: fptab[0] = pick = 42."),
        mk(callfp(idx("fptab", lit(1, "int")), []),
           "Table indirect call: fptab[1] = f22 = 22."),
        mk(callfp(idx("fptab", lit(2, "int")), []),
           "Table indirect call: fptab[2] = f33 = 33."),
        mk(bin("+", call("f22", []), call("f33", [])),
           "Direct calls: 22 + 33 = 55."),
        mk(["comma",
            loop("i", 0, 3, 1,
                 assign("vobs", bin("+", var("vobs"),
                                    callfp(idx("fptab", ["param", "i"]), [])))),
            var("vobs")],
           "Table iteration: sum fptab[0..2] = 42+22+33 = 97 (loop form).",
           form="loop", prelude=[assign("vobs", lit(0, "int"))]),
        mk(bin("==", fpaddr("f22"), fpaddr("f22")),
           "Designator equality (table entries consistent) -> 1."),
        mk(bin("!=", idx("fptab", lit(0, "int")), idx("fptab", lit(1, "int"))),
           "Distinct table entries: pick != f22 -> 1."),
        mk(callfp(["fpaddr", "fact"], [lit(3, "int")]),
           "Indirect call WITH argument: fact(3) = 6."),
    ]
    c += [
        mk(bin("+", callfp(idx("fptab", lit(0, "int")), []),
                callfp(idx("fptab", lit(2, "int")), [])),
           "Two table calls: 42 + 33 = 75."),
        mk(callfp(idx("fptab", lit(1, "int")), []),
           "Repeat table call (distinct check id): f22 = 22."),
        mk(bin("*", callfp(idx("fptab", lit(2, "int")), []), lit(2, "int")),
           "Table call result multiply: 33 * 2 = 66."),
        mk(call("f22", []), "Direct call f22() = 22 (table mirror)."),
        mk(call("f33", []), "Direct call f33() = 33 (table mirror)."),
    ]
    # M9.3a-ii widening (+11 executed; appended — stage-150 prefix frozen)
    c += [
        mk(bin("+", callfp(idx("fptab", lit(0, "int")), []),
                callfp(idx("fptab", lit(1, "int")), [])),
           "Two table calls summed: 42 + 22 = 64."),
        mk(bin("-", callfp(idx("fptab", lit(2, "int")), []),
                callfp(idx("fptab", lit(1, "int")), [])),
           "Two table calls differenced: 33 - 22 = 11."),
        mk(bin("*", callfp(idx("fptab", lit(0, "int")), []), lit(2, "int")),
           "Table call result doubled: 42 * 2 = 84."),
        mk(callfp(["fpaddr", "fact"], [lit(5, "int")]),
           "Indirect recursive call via designator: fact(5) = 120."),
        mk(callfp(["fpaddr", "fact"], [lit(6, "int")]),
           "Indirect recursive call via designator: fact(6) = 720."),
        mk(callfp(["fpaddr", "iseven"], [lit(5, "int")]),
           "Indirect mutual recursion: is_even(5) = 0."),
        mk(callfp(["fpaddr", "isodd"], [lit(5, "int")]),
           "Indirect mutual recursion: is_odd(5) = 1."),
        mk(callfp(["fpaddr", "deep16"], [lit(3, "int")]),
           "Indirect deep recursion: deep16(3) = 3."),
        mk(bin("==", idx("fptab", lit(0, "int")), fpaddr("pick")),
           "Table entry consistency: fptab[0] == pick -> 1."),
        mk(bin("!=", idx("fptab", lit(1, "int")), fpaddr("pick")),
           "Distinct table entry: fptab[1] != pick -> 1."),
        mk(bin("+", callfp(idx("fptab", lit(1, "int")), []),
                callfp(idx("fptab", lit(1, "int")), [])),
           "Repeated table call summed: 22 + 22 = 44."),
    ]
    return c


def b_varargs():
    """Variadic calls: default promotions, mixed widths, repeated va_start
    and proper va_end (plan boundaries; runtime-verified on target).
    c_text carries the FULL C call (varargs are not printed from the AST —
    explicit casts fix the actual-argument types for the promotion rules)."""
    c = [
        mk(call("vsum_u8", [lit(1, "int")], [255],
                c_text="vsum_u8(1, (uint8_t)255)"),
           "uint8_t arg default-promotes to int: 1 + 255 = 256."),
        mk(call("vsum_u8", [lit(0, "int")], [127],
                c_text="vsum_u8(0, (uint8_t)127)"),
           "int8 boundary arg: 0 + 127 = 127."),
        mk(call("vsum_u8", [lit(-1, "int")], [1],
                c_text="vsum_u8(-1, (uint8_t)1)"),
           "Negative fixed + promoted arg: -1 + 1 = 0."),
        mk(call("vsum_u8", [lit(255, "int")], [1],
                c_text="vsum_u8(255, (uint8_t)1)"),
           "Promotion boundary: 255 + 1 = 256."),
        mk(call("vsum_u8", [lit(100, "int")], [200],
                c_text="vsum_u8(100, (uint8_t)200)"),
           "Fixed 100 + 200 = 300."),
        mk(call("vsum_u8", [lit(0, "int")], [0],
                c_text="vsum_u8(0, (uint8_t)0)"),
           "Zero + zero = 0."),
        mk(call("vsum_u8", [lit(32500, "int")], [200],
                c_text="vsum_u8(32500, (uint8_t)200)"),
           "Fixed int near max + promoted: 32500 + 200 = 32700 (int, "
           "representable — M9.3a-ii: the 32767+255=33022 draft was "
           "int16 overflow, corrected here)."),
        mk(call("vsum_u16", [lit(0, "int")], [65535],
                c_text="vsum_u16(0, (uint16_t)65535)"),
           "uint16_t arg promotes to UNSIGNED int: 0 + 65535 (read as "
           "unsigned int per C99 6.5.2.2)."),
        mk(call("vsum_u16", [lit(1, "int")], [32768],
                c_text="vsum_u16(1, (uint16_t)32768)"),
           "uint16 boundary: 1 + 32768 = 32769 (unsigned int)."),
        mk(call("vsum_u16", [lit(32767, "int")], [32768],
                c_text="vsum_u16(32767, (uint16_t)32768)"),
           "uint16 max pair: 32767 + 32768 = 65535."),
        mk(call("vsum_u16", [lit(1, "int")], [32767],
                c_text="vsum_u16(1, (uint16_t)32767)"),
           "uint16 read: 1 + 32767 = 32768 (unsigned int)."),
        mk(call("vsum_u16", [lit(0, "int")], [1],
                c_text="vsum_u16(0, (uint16_t)1)"),
           "u16 read minimal: 0 + 1 = 1."),
        mk(call("vsum_u16", [lit(300, "int")], [300],
                c_text="vsum_u16(300, (uint16_t)300)"),
           "Fixed 300 + 300 = 600 (unsigned int)."),
        mk(call("vsum_u16", [lit(32767, "int")], [1],
                c_text="vsum_u16(32767, (uint16_t)1)"),
           "Fixed int16 max + 1 = 32768 (unsigned int)."),
        mk(call("vsum_u32", [lit(0, "int")], [4294967295],
                c_text="vsum_u32(0, (uint32_t)4294967295ul)"),
           "uint32_t arg stays unsigned long: 0 + 4294967295."),
        mk(call("vsum_u32", [lit(1, "int")], [1000000],
                c_text="vsum_u32(1, (uint32_t)1000000ul)"),
           "Mixed widths: 1 + 1000000 = 1000001 (uint32)."),
        mk(call("vsum_u32", [lit(32767, "int")], [4294934528],
                c_text="vsum_u32(32767, (uint32_t)4294934528ul)"),
           "Fixed int16 max + large vararg: 32767 + 4294934528 = "
           "4294967295."),
        mk(call("vsum_u32", [lit(0, "int")], [65536],
                c_text="vsum_u32(0, (uint32_t)65536ul)"),
           "u32 mixed: 0 + 65536 = 65536."),
        mk(call("vsum_u32", [lit(1, "int")], [1],
                c_text="vsum_u32(1, (uint32_t)1ul)"),
           "u32 minimal: 1 + 1 = 2."),
        mk(call("vtwice", [lit(0, "int")], [40], c_text="vtwice(0, 40, 7)"),
           "Repeated va_start: second pass RE-READS the first vararg: "
           "40 + 40 = 80 (third actual 7 passed, unread — rule)."),
        mk(call("vtwice", [lit(5, "int")], [2], c_text="vtwice(5, 2, 9)"),
           "Repeated va_start (second pair): 2 + 2 = 4."),
        mk(call("vtwice", [lit(0, "int")], [1], c_text="vtwice(0, 1, 2)"),
           "Repeated va_start (third pair): 1 + 1 = 2."),
        mk(call("vsum_u8", [lit(32000, "int")], [1],
                c_text="vsum_u8(32000, (uint8_t)1)"),
           "Fixed int + 1 near max: 32000 + 1 = 32001 (M9.3a-ii: the "
           "32767+1=32768 draft was int16 overflow, corrected here)."),
        mk(call("vsum_u16", [lit(-1, "int")], [65535],
                c_text="vsum_u16(-1, (uint16_t)65535)"),
           "Negative fixed converted to unsigned int: 65535 + 65535 mod "
           "2^16 = 65534."),
        mk(call("vsum_u32", [lit(-1, "int")], [1],
                c_text="vsum_u32(-1, (uint32_t)1ul)"),
           "(uint32_t)(-1) + 1 = 0 (mod 2^32)."),
    ]
    return c


def b_recursion():
    """Recursion and stack: defined depth, mutual recursion, large locals
    (plan boundaries; 2 KiB stack budget — depth <= 16 measured)."""
    c = [
        mk(call("fact", [lit(0, "int")]),
           "Recursion base: fact(0) = 1 (n <= 1)."),
        mk(call("fact", [lit(1, "int")]), "Recursion base: fact(1) = 1."),
        mk(call("fact", [lit(2, "int")]), "fact(2) = 2."),
        mk(call("fact", [lit(3, "int")]), "fact(3) = 6."),
        mk(call("fact", [lit(4, "int")]), "fact(4) = 24."),
        mk(call("fact", [lit(5, "int")]), "fact(5) = 120."),
        mk(call("fact", [lit(6, "int")]), "fact(6) = 720."),
        mk(call("fact", [lit(7, "int")]),
           "fact(7) = 5040 (largest int16-safe factorial)."),
        mk(call("iseven", [lit(0, "int")]), "Mutual recursion: is_even(0) = 1."),
        mk(call("iseven", [lit(4, "int")]), "Mutual: is_even(4) = 1."),
        mk(call("isodd", [lit(3, "int")]), "Mutual: is_odd(3) = 1."),
        mk(call("isodd", [lit(6, "int")]), "Mutual: is_odd(6) = 0."),
        mk(call("deep16", [lit(16, "int")]),
           "Defined depth 16 with large locals (pad[16], 32 B/frame): 16 "
           "(measured on target)."),
        mk(call("deep16", [lit(0, "int")]), "deep16(0) = 0 (base)."),
        mk(call("deep16", [lit(5, "int")]), "deep16(5) = 5."),
    ]
    c += [
        mk(call("iseven", [lit(1, "int")]), "Mutual: is_even(1) = 0."),
        mk(call("isodd", [lit(0, "int")]), "Mutual: is_odd(0) = 0."),
        mk(call("iseven", [lit(10, "int")]), "Mutual: is_even(10) = 1."),
        mk(call("isodd", [lit(9, "int")]), "Mutual: is_odd(9) = 1."),
        mk(call("deep16", [lit(1, "int")]), "deep16(1) = 1."),
        mk(call("deep16", [lit(12, "int")]), "deep16(12) = 12."),
        mk(call("fact", [lit(7, "int")]), "fact(7) repeat path: 5040."),
        mk(bin("+", call("fact", [lit(5, "int")]),
                call("fact", [lit(3, "int")])),
           "Two recursive results: 120 + 6 = 126."),
        mk(call("iseven", [lit(7, "int")]), "Mutual: is_even(7) = 0."),
        mk(call("deep16", [lit(8, "int")]), "deep16(8) = 8."),
        mk(call("fact", [lit(6, "int")]), "fact(6) repeat path: 720."),
        mk(call("isodd", [lit(2, "int")]), "Mutual: is_odd(2) = 0."),
        mk(call("iseven", [lit(2, "int")]), "Mutual: is_even(2) = 1."),
        mk(call("deep16", [lit(3, "int")]), "deep16(3) = 3."),
        mk(call("fact", [lit(4, "int")]), "fact(4) repeat path: 24."),
    ]
    return c


def b_control():
    """Control flow: short circuit, fallthrough, nested loops, switch
    density and exits (plan boundaries)."""
    reset = [assign("vside", lit(0, "int"))]
    c = [
        mk(["comma", bin("&&", lit(0, "int"), call("bump", [])),
            var("vside")],
           "Short-circuit &&: left false -> bump NOT run -> vside 0 "
           "(reset in prelude).", prelude=reset),
        mk(["comma", bin("&&", lit(1, "int"), call("bump", [])),
            var("vside")],
           "Short-circuit &&: left true -> bump runs -> vside 1.",
           prelude=reset),
        mk(["comma", bin("||", lit(1, "int"), call("bump", [])),
            var("vside")],
           "Short-circuit ||: left true -> bump NOT run -> vside 0.",
           prelude=reset),
        mk(["comma", bin("||", lit(0, "int"), call("bump", [])),
            var("vside")],
           "Short-circuit ||: left false -> bump runs -> vside 1.",
           prelude=reset),
    ]
    sw_cases = [[1, [assign("swr2", lit(10, "int"))]],
                [2, [assign("swr2", bin("+", var("swr2"), lit(1, "int"))),
                     BREAK()]],
                [3, [assign("swr2", lit(30, "int")), BREAK()]],
                [None, [assign("swr2", lit(99, "int"))]]]
    # swr2: second observable for switch (vside reserved for &&/||)
    for scrut, want_desc in ((1, "fallthrough 1->2 accumulate = 11"),
                             (2, "case 2 entry alone: reset 0, 0+1 = 1"),
                             (3, "case 3 break = 30"),
                             (9, "default = 99"),
                             (0, "default = 99")):
        c.append(mk(["comma",
                     sw(lit(scrut, "int"), sw_cases),
                     var("swr2")],
                    "Switch %s." % want_desc,
                    prelude=[assign("swr2", lit(0, "int"))],
                    form="switch"))
    # density: 8 cases
    dense = [[k, [assign("swr2", bin("*", lit(k, "int"), lit(10, "int"))),
                  BREAK()]] for k in range(8)]
    dense.append([None, [assign("swr2", lit(-1, "int"))]])
    for k in range(8):
        c.append(mk(["comma", sw(lit(k, "int"), dense), var("swr2")],
                    "Switch density: case %d -> %d." % (k, k * 10),
                    prelude=[assign("swr2", lit(0, "int"))],
                    form="switch"))
    # nested loops
    c += [
        mk(["comma",
            loop("i", 0, 3, 1,
                 loop("j", 0, 3, 1,
                      assign("vobs", bin("+", var("vobs"), lit(1, "int"))))),
            var("vobs")],
           "Nested loops 3x3: vobs = 9.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 3, 1,
                 loop("j", 0, 4, 1,
                      assign("vobs", bin("+", var("vobs"), lit(1, "int"))))),
            var("vobs")],
           "Nested loops 3x4: vobs = 12.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 6, 2,
                 assign("vobs", bin("+", var("vobs"), lit(1, "int")))),
            var("vobs")],
           "Loop step 2: trips i=0,2,4 -> vobs = 3.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 10, 1,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "Explicit termination i < 10: sum 0..9 = 45.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 10, 0, -1,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "Descending loop i > 0 step -1: sum 10..1 = 55.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
    ]
    c += [
        mk(["comma", sw(lit(1, "int"), dense), var("swr2")],
           "Switch density repeat: case 1 -> 10.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        mk(["comma", sw(lit(7, "int"), dense), var("swr2")],
           "Switch density: case 7 -> 70.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        mk(["comma",
            loop("i", 0, 5, 1,
                 assign("vobs", bin("+", var("vobs"), lit(2, "int")))),
            var("vobs")],
           "Loop accumulate constant: 5 trips * 2 = 10.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 1, 4, 1,
                 assign("vobs", bin("*", var("vobs"),
                                    bin("+", ["param", "i"], lit(1, "int"))))),
            var("vobs")],
           "Loop product: (1+1)*(2+1)*(3+1) = 24 (vobs seeded 1).",
           prelude=[assign("vobs", lit(1, "int"))], form="loop"),
    ]
    # M9.3a-ii widening (+19 executed; appended — stage-150 prefix frozen)
    dense16 = [[k, [assign("swr2", bin("*", lit(k, "int"), lit(10, "int"))),
                   BREAK()]] for k in range(16)]
    dense16.append([None, [assign("swr2", lit(-1, "int"))]])
    c += [
        mk(["comma", bin("&&", bin("&&", lit(0, "int"), lit(0, "int")),
                        call("bump", [])), var("vside")],
           "Short-circuit && chain: leftmost false -> bump NOT run -> 0.",
           prelude=reset),
        mk(["comma", bin("&&", bin("&&", lit(1, "int"), lit(0, "int")),
                        call("bump", [])), var("vside")],
           "Short-circuit && chain: second false -> bump NOT run -> 0.",
           prelude=reset),
        mk(["comma", bin("&&", bin("&&", lit(1, "int"), lit(1, "int")),
                        call("bump", [])), var("vside")],
           "Short-circuit && chain: both true -> bump runs -> 1.",
           prelude=reset),
        mk(["comma", bin("||", bin("||", lit(0, "int"), lit(0, "int")),
                        call("bump", [])), var("vside")],
           "Short-circuit || chain: both false -> bump runs -> 1.",
           prelude=reset),
        mk(["comma", bin("||", lit(1, "int"), call("bump", [])),
            var("vside")],
           "Short-circuit || chain: leftmost true -> bump NOT run -> 0.",
           prelude=reset),
    ]
    for scrut in (8, 9, 10, 11):
        c.append(mk(["comma", sw(lit(scrut, "int"), dense16), var("swr2")],
                    "Switch density 16: case %d -> %d." % (scrut, scrut * 10),
                    prelude=[assign("swr2", lit(0, "int"))],
                    form="switch"))
    c += [
        mk(["comma",
            loop("i", 1, 6, 1,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "Loop sum 1..5: 15.", prelude=[assign("vobs", lit(0, "int"))],
           form="loop"),
        mk(["comma",
            loop("i", 20, 31, 5,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "Loop step 5 from 20: trips 20,25,30 -> sum 75.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 1, 1,
                 assign("vobs", bin("+", var("vobs"), lit(7, "int")))),
            var("vobs")],
           "Single-trip loop (count boundary): vobs = 7.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 6, 1,
                 assign("vobs", bin("+", var("vobs"), lit(3, "int")))),
            var("vobs")],
           "Loop accumulate constant: 6 trips * 3 = 18.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 5, 0, -1,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "Descending loop 5..1: sum 15.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 2, 1,
                 loop("j", 0, 2, 1,
                      assign("vobs", bin("+", var("vobs"), lit(1, "int"))))),
            var("vobs")],
           "Nested loops 2x2: vobs = 4.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
    ]
    for scrut in (4, 5, 6):
        c.append(mk(["comma", sw(lit(scrut, "int"), sw_cases), var("swr2")],
                    "Switch default family: scrut %d -> default 99." % scrut,
                    prelude=[assign("swr2", lit(0, "int"))],
                    form="switch"))
    c += [
        mk(["comma",
            loop("i", 0, 5, 1,
                 assign("vobs", bin("+", var("vobs"),
                                     cond(bin(">", ["param", "i"],
                                               lit(2, "int")),
                                          lit(10, "int"), lit(1, "int"))))),
            var("vobs")],
           "Loop with conditional body: 1+1+1+10+10 = 23.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
    ]
    return c


def b_volatile():
    """Volatile access: exact read/write order where required, repeated
    reads (plan boundaries; hardware RMW is level R — out of CPU scope)."""
    c = [
        mk(bin("==", var("vobs"), var("vobs")),
           "Repeated volatile read: two reads of vobs compare equal -> 1 "
           "(no intervening write)."),
        mk(comma(assign("vobs", lit(77, "int")), var("vobs")),
           "Write-then-read order: vobs = 77 then read -> 77."),
        mk(comma(assign("vobs", lit(1, "int")),
                 comma(assign("vobs2", lit(2, "int")),
                       bin("+", var("vobs"), var("vobs2")))),
           "Interleaved writes then reads: 1 + 2 = 3 (sequence preserved)."),
        mk(comma(assign("vobs2", lit(9, "int")),
                 comma(assign("vobs", bin("+", var("vobs2"), lit(1, "int"))),
                       var("vobs"))),
           "Cross-static order: vobs2 = 9; vobs = 9+1; read vobs -> 10."),
        mk(bin("==", var("va"), var("va")),
           "Repeated read of frozen volatile va -> 1."),
        mk(comma(assign("vobs", var("wffff")), var("vobs")),
           "Copy through volatile: vobs = 0xFFFF -> 65535."),
    ]
    c += [
        mk(bin("==", var("vobs2"), var("vobs2")),
           "Repeated read vobs2 -> 1."),
        mk(comma(assign("vobs", lit(0, "int")), var("vobs")),
           "Write zero then read -> 0."),
        mk(comma(assign("vobs", lit(32767, "int")), var("vobs")),
           "Write int16 max through u16 volatile: 32767."),
        mk(comma(assign("vobs", lit(65535, "int")), var("vobs")),
           "Write 65535 through u16 volatile (mod): 65535."),
        mk(bin("+", var("bss1"), var("vobs")),
           "Read BSS volatile + written static: 0 + current vobs (prelude "
           "sets vobs).", prelude=[assign("vobs", lit(5, "int"))]),
        mk(comma(assign("vobs2", bin("*", var("wff"), lit(2, "int"))),
                 var("vobs2")),
           "Compute-then-store-then-read: 255*2 = 510."),
        mk(bin("<", var("vobs"), var("vobs2")),
           "Compare two volatile statics (prelude orders writes).",
           prelude=[assign("vobs", lit(1, "int")),
                    assign("vobs2", lit(2, "int"))]),
        mk(comma(unwrite("su", "u", lit(0x1234, "unsigned int")),
                 unread("su", "u")),
           "Union volatile write-read: 0x1234.",
           stmts=["su.u = 0x1234;"], form="raw", final_c="su.u"),
    ]
    # M9.3a-ii widening (+11 executed; appended — stage-150 prefix frozen)
    c += [
        mk(comma(assign("vobs", lit(100, "int")), var("vobs")),
           "Write-then-read order: vobs = 100 then read -> 100."),
        mk(comma(assign("vobs", var("sff")), var("vobs")),
           "Signed-source copy through volatile: vobs = (int8)-1 stored "
           "as unsigned int -> 65535."),
        mk(comma(assign("vobs", lit(5, "int")),
                 comma(assign("vobs2", lit(6, "int")),
                       bin("+", var("vobs"), var("vobs2")))),
           "Interleaved writes then reads: 5 + 6 = 11 (sequence "
           "preserved)."),
        mk(comma(assign("vobs", lit(9, "int")),
                 bin("+", var("vobs"), var("vobs"))),
           "Repeated volatile read after write: 9 + 9 = 18."),
        mk(comma(assign("vobs", lit(1, "int")),
                 bin("+", var("vobs"), var("bss2"))),
           "Read written volatile + BSS volatile: 1 + 0 = 1."),
        mk(comma(assign("vobs", var("vobs2")), var("vobs")),
           "Volatile-to-volatile copy: vobs = vobs2 -> 4.",
           prelude=[assign("vobs", lit(3, "int")),
                    assign("vobs2", lit(4, "int"))]),
        mk(comma(assign("vobs2", var("wffff")), var("vobs2")),
           "Copy through volatile: vobs2 = 0xFFFF -> 65535."),
        mk(comma(assign("vobs2", var("wffff")),
                 comma(assign("vobs", bin("+", var("vobs2"), lit(1, "int"))),
                       var("vobs"))),
           "Compute-then-store chain: (65535 + 1) mod 2^16 = 0."),
        mk(["comma", unwrite("su", "u", lit(0x5678, "unsigned int")),
            unread("su", "u")],
           "Union volatile write-read: 0x5678 (distinct value).",
           stmts=["su.u = 0x5678;"], form="raw", final_c="su.u"),
        mk(comma(assign("vobs", var("bff")), var("vobs")),
           "Copy through volatile: vobs = 255."),
        mk(bin("<", var("vobs"), var("vobs2")),
           "Compare volatile pair 10 < 20 -> 1 (prelude orders writes).",
           prelude=[assign("vobs", lit(10, "int")),
                    assign("vobs2", lit(20, "int"))]),
    ]
    return c


def b_init():
    """Initialisation: BSS, static lifetime, local aggregates, designated
    fields, startup ordering (plan boundaries)."""
    c = [
        mk(var("bss1"), "BSS static reads 0 (uninitialised)."),
        mk(var("bss2"), "BSS static 2 reads 0."),
        mk(bin("==", var("wptr"), nulllit()),
           "BSS pointer reads NULL -> 1."),
        mk(["comma", assign("vobs", lit(123, "int")), var("vobs")],
           "Static lifetime: write then read in the same case -> 123."),
        mk(var("va"), "Startup ordering: initialiser visible at first read "
           "(va = 60000)."),
        mk(var("vbyte"), "Startup ordering: vbyte = 255."),
        mk(idx("varr2", lit(1, "int")),
           "Designated field init: varr2[1] = 9 (positional rest 0)."),
        mk(idx("varr2", lit(2, "int")), "Designated partial: [2] = 0."),
        mk(["comma", assign("vobs", lit(0, "int")),
            sfield(sref("sp"), "a")],
           "Struct designated-style init via stmts: sp.a = 1.",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(call("deep16", [lit(2, "int")]),
           "Local aggregate: deep16 pad[16] locals initialise per call "
           "(rule; value path 2)."),
        mk(unread("su", "u"), "Union BSS: su.u = 0 (reset stmt).",
           stmts=["su.u = 0;"]),
        mk(idx("carr", lit(0, "int")), "Const array initialiser: carr[0] = 7."),
        mk(lit(0, "int", "EA"), "Enum initialiser: EA = 0."),
    ]
    c += [
        mk(var("vch1"), "Startup char static: 200 (plain char unsigned)."),
        mk(var("v16a"), "Startup int16 static: 20000."),
        mk(var("v32a"), "Startup uint32 static: 4000000000."),
        mk(bin("+", var("bss1"), lit(1, "int")), "BSS + 1 = 1 (int)."),
        mk(bin("*", var("bss2"), lit(7, "int")), "BSS * 7 = 0."),
        mk(idx("strlit", lit(0, "int")), "String literal init: 'A' = 65."),
        mk(idx("m2", lit(0, "int")), "Array init: m2[0] = 10."),
        mk(["comma", assign("bss1", lit(42, "int")), var("bss1")],
           "BSS then assign: static lifetime -> 42."),
        mk(["comma", assign("vobs", idx("varr", lit(3, "int"))), var("vobs")],
           "Copy from array init: varr[3] = 40."),
        mk(sfield(sref("sn"), "c"), "Struct init via stmts: sn.c = 7.",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
    ]
    # M9.3a-ii widening (+22 executed; appended — stage-150 prefix frozen)
    c += [
        mk(["comma", assign("bss2", lit(5, "int")), var("bss2")],
           "BSS then assign: static lifetime -> 5."),
        mk(["comma", assign("bss2", lit(5, "int")),
            ["comma", assign("bss1", bin("+", var("bss2"), lit(1, "int"))),
             var("bss1")]],
           "BSS computed init: bss1 = bss2 + 1 = 6 (static lifetime)."),
        mk(var("vch1"), "Startup char static vch1 = 200 (plain char "
           "unsigned)."),
        mk(var("vch2"), "Startup char static vch2 = 56."),
        mk(bin("-", var("vch1"), var("vch2")),
           "Startup char difference: 200 - 56 = 144."),
        mk(bin("+", var("v16a"), lit(1, "int")),
           "Startup int16 arithmetic: 20000 + 1 = 20001."),
        mk(bin(">", var("v32a"), var("v16a")),
           "Startup mixed-width comparison: 4000000000 > 20000 -> 1 "
           "(usual arithmetic conversions)."),
        mk(bin("+", idx("varr", lit(1, "int")), idx("varr", lit(2, "int"))),
           "Array init pair sum: varr[1] + varr[2] = 20 + 30 = 50."),
        mk(idx("carr", lit(1, "int")), "Const array initialiser: carr[1] = 8."),
        mk(bin("+", idx("varr2", lit(0, "int")), idx("varr2", lit(1, "int"))),
           "Designated init pair: varr2[0] + varr2[1] = 0 + 9 = 9."),
        mk(lit(7, "int", "EB"), "Enum initialiser read: EB = 7."),
        mk(lit(300, "int", "EC"), "Enum initialiser read: EC = 300."),
        mk(["comma", assign("vobs", lit(0, "int")),
            sfield(sref("sp"), "b")],
           "Struct init read: sp.b = 515 (stmts mirror STRUCTS_V2).",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(["comma", unwrite("su", "u", lit(7, "int")), unread("su", "u")],
           "Union init write-read: su.u = 7.",
           stmts=["su.u = 7;"], form="raw", final_c="su.u"),
        mk(var("w0100"), "Startup uint16 static: 0x0100 = 256."),
        mk(var("w7fff"), "Startup int16 static: 0x7FFF = 32767."),
        mk(var("w8000"), "Startup int16 static: 0x8000 = -32768."),
        mk(var("wabcd"), "Startup uint16 static: 0xABCD = 43981."),
        mk(var("lmax"), "Startup int32 static: INT32_MAX = 2147483647."),
        mk(var("lmin"), "Startup int32 static: INT32_MIN = -2147483648."),
        mk(var("lu32max"), "Startup uint32 static: 4294967295."),
        mk(var("q32"), "Startup uint64 static: 2^32 = 4294967296."),
    ]
    return c


# --------------------------------------------------------------------------
# Assembly
# --------------------------------------------------------------------------

CATEGORY_PLAN = [
    # (category label, builder, n600, n150, id prefix)
    ("integer arithmetic", b_arith, 70, 13, "A"),
    ("conversions", b_conv, 70, 13, "V"),
    ("promotions", b_promo, 40, 7, "PR"),
    ("bitwise", b_bitwise, 50, 9, "B"),
    ("shifts", b_shifts, 40, 9, "SH"),
    ("pointers", b_ptrs, 50, 10, "PT"),
    ("arrays", b_arrays, 40, 7, "AR"),
    ("structs/unions", b_structs, 50, 9, "ST"),
    ("bitfields", b_bitfields, 40, 7, "BF"),
    ("function pointers", b_fptrs, 25, 5, "FP"),
    ("variadic calls", b_varargs, 25, 5, "VC"),
    ("recursion/stack", b_recursion, 25, 5, "RC"),
    ("control flow", b_control, 45, 9, "CF"),
    ("volatile access", b_volatile, 25, 4, "VO"),
    ("initialisation", b_init, 45, 8, "IN"),
]

# M9.3a-ii batch-split model (MEASURED, not estimated from nothing):
# corpus150 worst configuration 11,454 B / 149 cases ~= 77 B/case
# (Os-noflto, 2026-12-25 evidence); budget ~23 KB (23,552 B) with a
# ~5 KB margin for per-batch fixed overhead (statics + functions +
# emit_n). 200 cases/batch keeps every batch ~18 KB — under budget in
# all measured configurations. The runner re-measures every batch with
# the driver's memory report (loud overflow refusal, never a claim).
BATCH_CASES = 200
BUDGET_BYTES = 23552


def merge_env(frozen):
    statics = {k: dict(v) for k, v in frozen["statics"].items()}
    for name, t, v, bss in STATICS_V2:
        st = {"type": t, "value": v}
        if bss:
            st["bss"] = True
        statics[name] = st
    arrays = {k: dict(v, values=list(v["values"]))
              for k, v in frozen["arrays"].items()}
    for name, t, vals in ARRAYS_V2:
        arrays[name] = {"type": t, "values": list(vals)}
    funcs = {k: dict(v) for k, v in frozen["funcs"].items()}
    funcs.update(FUNCS_V2)
    abi = {k: dict(v) for k, v in frozen["abi_facts"].items()}
    abi.update(ABI_V2)
    return {"statics": statics, "arrays": arrays, "funcs": funcs,
            "abi_facts": abi, "structs": STRUCTS_V2, "unions": UNIONS_V2}


def expr_doc(spec):
    form = spec.get("form", "expr")
    if form == "expr":
        return c_expr(spec["ast"], spec.get("cvar"))
    if form == "loop":
        return "loop statement; observe %s" % c_expr(spec["ast"][2],
                                                     spec.get("cvar"))
    if form == "switch":
        return "switch statement; observe %s" % c_expr(spec["ast"][2],
                                                       spec.get("cvar"))
    if form == "raw":
        return spec["final_c"]
    raise SystemExit("gen_corpus: bad form %r" % form)


def build_records(frozen, env):
    """Build + VALIDATE the STAGE-150 records (this package's scope; the
    600-column counts in CATEGORY_PLAN are documentation for the deferred
    M9.3a-ii package). Hard-errors on any unexpected Reject/Ledger, count
    mismatch, duplicate ID, or unemittable result. Stage-150 slices are
    executed-only (exclusion-validation cases are stage-600)."""
    records = []
    seen_ids = set()
    coverage = []
    for cat, builder, n6, n15, prefix in CATEGORY_PLAN:
        c = builder()
        executed = [sp for sp in c if sp["executed"]]
        if len(executed) < n15:
            raise SystemExit("gen_corpus: %s has %d executed (want >= %d "
                             "for stage 150)" % (cat, len(executed), n15))
        c15 = executed[:n15]
        coverage.append((cat, n15, len(executed)))
        for i, spec in enumerate(c15, 1):
            cid = "%s%03d" % (prefix, i)
            if cid in seen_ids:
                raise SystemExit("gen_corpus: duplicate id %s" % cid)
            seen_ids.add(cid)
            rec = {
                "id": cid, "category": cat, "stage": "150",
                "executed": True, "rule": spec["rule"],
                "ast": spec["ast"],
            }
            if spec.get("stmts"):
                rec["stmts"] = spec["stmts"]
            if spec.get("prelude"):
                rec["prelude"] = spec["prelude"]
            if spec.get("cvar"):
                rec["cvar"] = spec["cvar"]
            if spec.get("form", "expr") != "expr":
                rec["form"] = spec["form"]
            if spec.get("form") == "raw":
                rec["final_c"] = spec["final_c"]
            probe = {"ast": spec["ast"],
                     "prelude": spec.get("prelude", [])}
            try:
                res = EV.eval_case(probe, env)
            except EV.Reject as rx:
                raise SystemExit("gen_corpus: %s REJECTED unexpectedly: %s"
                                 % (cid, rx))
            except EV.Ledger as lx:
                raise SystemExit("gen_corpus: %s LEDGER unexpectedly: %s"
                                 % (cid, lx))
            if res["value"] is None:
                raise SystemExit("gen_corpus: %s emitted NULL" % cid)
            if res["type"] == "pointer" or res["type"].startswith("struct"):
                raise SystemExit("gen_corpus: %s unemittable type %s"
                                 % (cid, res["type"]))
            rec["type"] = res["type"]
            rec["value"] = res["value"]
            rec["expr_c"] = expr_doc(spec)
            records.append(rec)
    # frozen records FIRST (frame order = corpus order), verbatim + stage
    frozen_recs = []
    for fc in frozen["cases"]:
        rec = dict(fc)
        rec["stage"] = "frozen30"
        rec["frozen"] = True
        frozen_recs.append(rec)
    records = frozen_recs + records
    return records, coverage


def build_records600(frozen, env):
    """Build + VALIDATE the FULL 600-stage records (M9.3a-ii): frozen 30
    verbatim + per category the first n600 EXECUTED cases (stage '150' up
    to the n15 boundary, '600' beyond) + ALL exclusion-validation cases
    (stage '600', executed=false, excl_class — asserted here AND by the
    evaluator self-test cross-check). The stage-150 prefix is
    byte-identical to build_records (append-only widening). Hard-errors
    on count shortfall, duplicate ID, or a wrong Reject/Ledger class."""
    records = []
    seen_ids = set()
    coverage = []
    for cat, builder, n6, n15, prefix in CATEGORY_PLAN:
        c = builder()
        executed = [sp for sp in c if sp["executed"]]
        if len(executed) < n6:
            raise SystemExit("gen_corpus: %s has %d executed (want >= %d "
                             "for stage 600)" % (cat, len(executed), n6))
        coverage.append((cat, n15, n6, len(executed)))
        for i, spec in enumerate(executed[:n6], 1):
            cid = "%s%03d" % (prefix, i)
            if cid in seen_ids:
                raise SystemExit("gen_corpus: duplicate id %s" % cid)
            seen_ids.add(cid)
            rec = {
                "id": cid, "category": cat,
                "stage": "150" if i <= n15 else "600",
                "executed": True, "rule": spec["rule"],
                "ast": spec["ast"],
            }
            if spec.get("stmts"):
                rec["stmts"] = spec["stmts"]
            if spec.get("prelude"):
                rec["prelude"] = spec["prelude"]
            if spec.get("cvar"):
                rec["cvar"] = spec["cvar"]
            if spec.get("form", "expr") != "expr":
                rec["form"] = spec["form"]
            if spec.get("form") == "raw":
                rec["final_c"] = spec["final_c"]
            probe = {"ast": spec["ast"],
                     "prelude": spec.get("prelude", [])}
            try:
                res = EV.eval_case(probe, env)
            except EV.Reject as rx:
                raise SystemExit("gen_corpus: %s REJECTED unexpectedly: %s"
                                 % (cid, rx))
            except EV.Ledger as lx:
                raise SystemExit("gen_corpus: %s LEDGER unexpectedly: %s"
                                 % (cid, lx))
            if res["value"] is None:
                raise SystemExit("gen_corpus: %s emitted NULL" % cid)
            if res["type"] == "pointer" or res["type"].startswith("struct"):
                raise SystemExit("gen_corpus: %s unemittable type %s"
                                 % (cid, res["type"]))
            rec["type"] = res["type"]
            rec["value"] = res["value"]
            rec["expr_c"] = expr_doc(spec)
            records.append(rec)
        for j, spec in enumerate(
                [sp for sp in c if not sp["executed"]], 1):
            cid = "%sE%02d" % (prefix, j)
            if cid in seen_ids:
                raise SystemExit("gen_corpus: duplicate id %s" % cid)
            seen_ids.add(cid)
            rec = {"id": cid, "category": cat, "stage": "600",
                   "executed": False, "rule": spec["rule"],
                   "ast": spec["ast"],
                   "excl_class": spec["expected"],
                   "excl_reason": spec["excl_reason"],
                   "type": None, "value": None,
                   "expr_c": expr_doc(spec)}
            probe = {"ast": spec["ast"]}
            try:
                res = EV.eval_case(probe, env)
            except EV.Reject:
                if spec["expected"] != "Reject":
                    raise SystemExit("gen_corpus: %s expected %s, got "
                                     "Reject" % (cid, spec["expected"]))
            except EV.Ledger as lx:
                if (spec["expected"] != "impl-defined"
                        or getattr(lx, "cls", None) != "impl-defined"):
                    raise SystemExit("gen_corpus: %s expected %s, got "
                                     "Ledger(%s)"
                                     % (cid, spec["expected"],
                                        getattr(lx, "cls", "?")))
            else:
                raise SystemExit("gen_corpus: %s expected %s, got value %r"
                                 % (cid, spec["expected"], res))
            records.append(rec)
    frozen_recs = []
    for fc in frozen["cases"]:
        rec = dict(fc)
        rec["stage"] = "frozen30"
        rec["frozen"] = True
        frozen_recs.append(rec)
    records = frozen_recs + records
    return records, coverage


def write_corpus(path, corpus_id, cases, env, batches=None):
    corpus = {
        "corpus_version": CORPUS_VERSION,
        "corpus_id": corpus_id,
        "frozen": FROZEN_DATE,
        "generated_by": "gen_corpus.py v%s" % GENERATOR_VERSION,
        "target": "model-b",
        "note": ("M9.3a widened corpus (plan §5 M9.3): frozen 30 (corpus30.json "
                 "v1, stable IDs) + generated records with stage flags. "
                 "Expected stream derived by evaluator.py — never inside the "
                 "program under test. Exclusion-validation cases "
                 "(executed=false) validate Reject/Ledger rules; ledger_cases "
                 "are tracked separately (LD1-LD6, unchanged)."),
        "abi_facts": env["abi_facts"],
        "statics": env["statics"],
        "arrays": env["arrays"],
        "funcs": env["funcs"],
        "structs": env["structs"],
        "unions": env["unions"],
        "cases": cases,
        "ledger_cases": json.load(open(FROZEN_JSON))["ledger_cases"],
    }
    if batches is not None:
        corpus["batches"] = batches
    with open(path, "w") as fh:
        json.dump(corpus, fh, indent=1)
        fh.write("\n")


def main(argv):
    # D2: strict argument handling — --out is HONOURED (disposable-output
    # contract); unknown arguments are a HARD error, never silent.
    flags = set()
    out_dir = HERE
    i = 0
    while i < len(argv):
        if argv[i] == "--out":
            if i + 1 >= len(argv):
                raise SystemExit("gen_corpus: --out needs a directory")
            out_dir = argv[i + 1]
            i += 2
            continue
        if argv[i] in ("--check", "--single"):
            flags.add(argv[i])
            i += 1
            continue
        raise SystemExit("gen_corpus: unknown argument %r "
                         "(D2: never silent)" % argv[i])
    check_only = "--check" in flags
    single_only = "--single" in flags

    with open(FROZEN_JSON) as fh:
        frozen = json.load(fh)
    env = merge_env(frozen)
    records, coverage = build_records(frozen, env)
    records600, coverage600 = build_records600(frozen, env)

    cases150 = [r for r in records if r["stage"] in ("frozen30", "150")]
    n15_ex = sum(1 for r in cases150 if not r["executed"])
    print("corpus150: %d records (%d executed, %d exclusion-validation)"
          % (len(cases150), len(cases150) - n15_ex, n15_ex))
    executed600 = [r for r in records600 if r["executed"]]
    n600_ex = len(records600) - len(executed600)
    print("corpus600: %d records (%d executed, %d exclusion-validation)"
          % (len(records600), len(executed600), n600_ex))
    print("%-20s %5s %5s %9s" % ("category", "150", "600", "exec-available"))
    for (cat, n15, navail), (_c, _n15, n6, _nav6) in zip(coverage,
                                                         coverage600):
        print("%-20s %5d %5d %9d" % (cat, n15, n6, navail))
    nb = (len(executed600) + BATCH_CASES - 1) // BATCH_CASES
    print("batch plan: %d batch(es) x <= %d cases (budget %d B, "
          "measured ~77 B/case)" % (nb, BATCH_CASES, BUDGET_BYTES))
    if check_only:
        print("gen_corpus: --check OK (no writes)")
        return 0

    fx_dir = os.path.join(out_dir, "fixtures")
    os.makedirs(fx_dir, exist_ok=True)
    write_corpus(os.path.join(out_dir, "corpus150.json"), "corpus150",
                 cases150, env)
    emit_fixture(os.path.join(fx_dir, "corpus150.c"),
                 {"corpus_id": "corpus150", "statics": env["statics"],
                  "arrays": env["arrays"]}, cases150)
    print("wrote %s/corpus150.json + fixtures/corpus150.c" % out_dir)

    # corpus600: single image (measurement artifact) + batch splits
    # (batch map recorded in the JSON; the runner concatenates the batch
    # frames — E/! stripped per batch — into the full expected frame).
    batches = None
    if not single_only:
        batches = [[r["id"] for r in executed600[k:k + BATCH_CASES]]
                   for k in range(0, len(executed600), BATCH_CASES)]
    write_corpus(os.path.join(out_dir, "corpus600.json"), "corpus600",
                 records600, env, batches=batches)
    emit_fixture(os.path.join(fx_dir, "corpus600.c"),
                 {"corpus_id": "corpus600", "statics": env["statics"],
                  "arrays": env["arrays"]}, records600)
    print("wrote %s/corpus600.json + fixtures/corpus600.c (single image)"
          % out_dir)
    if batches is not None:
        for k, b in enumerate(batches, 1):
            bcases = [r for r in executed600 if r["id"] in set(b)]
            emit_fixture(os.path.join(fx_dir, "corpus600-b%d.c" % k),
                         {"corpus_id": "corpus600-b%d" % k,
                          "statics": env["statics"],
                          "arrays": env["arrays"]}, bcases)
        print("wrote fixtures/corpus600-b%d.c (batches of <= %d cases)"
              % (len(batches), BATCH_CASES))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
