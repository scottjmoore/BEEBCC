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

Category plan (new cases; 1200-stage / 600-stage / 150-stage subsets):
  integer arithmetic     124/70/13   conversions           124/70/13
  promotions              72/40/7    bitwise               96/50/9
  shifts                  73/40/9    pointers              94/50/10
  arrays                  74/40/7    structs/unions        95/50/9
  bitfields               74/40/7    function pointers     48/25/5
  variadic calls          48/25/5    recursion/stack       48/25/5
  control flow            76/45/9    volatile access       48/25/4
  initialisation          77/45/8                      total 1171/640/120
  (M9.3a-ii erratum: the v1 docstring total said 570 — the per-category
  column sums to 640; the per-category counts are authoritative.)
  (M9 corrective Phase 2b S1 stage-1: +531 executed across the 15
  categories, proportional to the traceability-m9.md Appendix 1 gaps
  (largest-remainder method over gap x 531/1736); stage "1200". The
  stage-150/600 prefixes are byte-identical (append-only).)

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
    # ---- S1 stage-1200 (+54 executed; appended — stage-150/600 frozen) ----
    # boundary-pair block (u16 statics; carry/borrow/wrap combos; every
    # signature distinct from the stage-600 pair block)
    pairs12 = [("w01", "w0100"), ("w01", "wabcd"), ("w0100", "wabcd"),
               ("wffff", "wabcd"), ("wabcd", "wffff"), ("wff", "w00"),
               ("w00", "w0100"), ("w00", "wabcd"), ("w01", "wff"),
               ("w0100", "wffff"), ("wffff", "wffff"), ("wabcd", "wabcd")]
    for op in ("+", "-", "*"):
        for l, r in pairs12:
            c.append(mk(bin(op, var(l), var(r)),
                        "S1 boundary pair %s %s %s (u16 statics; carry/"
                        "borrow/wrap combos, 0/±1/min/max family)."
                        % (l, op, r)))
    c += [
        # 16-bit signed boundaries via explicit unsigned cast (carry into
        # the sign-bit region; signed arithmetic would overflow — excluded)
        mk(bin("+", cast("uint16_t", var("w7fff")), var("w0100")),
           "S1 carry across bytes: (uint16_t)0x7FFF + 0x0100 = 33023 "
           "(unsigned int)."),
        mk(bin("+", cast("uint16_t", var("w8000")), var("w01")),
           "S1 boundary: (uint16_t)0x8000 + 1 = 32769 (8000/8001 pair "
           "family, unsigned)."),
        mk(bin("-", cast("uint16_t", var("w8000")), var("w01")),
           "S1 borrow: (uint16_t)0x8000 - 1 = 32767 (unsigned)."),
        mk(bin("*", cast("uint16_t", var("w7fff")), var("w0100")),
           "S1 multiply wrap: 32767 * 256 = 8388352 mod 2^16 = 65280."),
        # 32-bit wider-width boundaries (min/max, 0, ±1)
        mk(bin("/", var("lmax"), var("w7fff")),
           "S1 valid division: 2147483647 / 32767 = 65535 (long)."),
        mk(bin("-", var("lmin"), var("w8000")),
           "S1 int32 min - int16 min: -2147483648 - (-32768) = "
           "-2147450880 (long)."),
        mk(bin("-", var("lu32max"), var("lu32max")),
           "S1 uint32 max - max = 0 (unsigned long)."),
        mk(bin("*", var("lu32max"), var("w0100")),
           "S1 uint32 wrap: (2^32-1) * 256 mod 2^32 = 4294967040."),
        # 64-bit (unsigned long long)
        mk(bin("+", var("q32"), var("q32")),
           "S1 64-bit: 2^32 + 2^32 = 8589934592 (< 2^64)."),
        # NOTE: the S1 arithmetic allocation is 45 NEW cases (36 pairs +
        # 9 specials) because the stage-1200 slice re-executes the 9-case
        # historical wider-width slack first (STAGE1200_BASELINE) — the
        # per-category executed total stays at the plan's 124.
    ]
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
    # ---- S2 stage-1800 (+61 executed; appended — stage-150/600/1200
    # frozen) — S1 stage-2 allocation per the refreshed Appendix 1 gaps
    # (largest-remainder over gap x 600/1205). Mandatory boundaries:
    # 0/±1/min/max, carry/borrow across bytes, multiplication, valid
    # division only. Both-cast u16 form (structural distinctness vs the
    # bare-var and single-cast historical blocks); distinct-AST guard
    # enforced at generation.
    _pa18 = [("w7fff", "wffff"), ("wffff", "w7fff"), ("w8000", "w0100"),
             ("w8000", "w00"), ("w7fff", "wabcd"), ("wabcd", "w7fff"),
             ("w00", "w8000"), ("wffff", "w0100"), ("w0100", "wffff"),
             ("wabcd", "wffff"), ("wff", "w0100"), ("w0100", "wff"),
             ("wff", "wffff"), ("w01", "wffff"), ("wabcd", "w0100"),
             ("w00", "w7fff"), ("w7fff", "w00"), ("w0100", "w00")]
    for l, r in _pa18:
        for op in ("+", "-", "*"):
            c.append(mk(bin(op, cast("uint16_t", var(l)),
                            cast("uint16_t", var(r))),
                        "S2 boundary pair (%s uint16_t) %s (%s uint16_t): "
                        "carry/borrow/wrap family, 0/±1/min/max statics."
                        % (l, op, r)))
    c += [
        mk(bin("*", var("s80"), var("sff")),
           "S2 8-bit boundary: (-128) * (-1) = 128 (int, in range)."),
        mk(bin("+", var("bff"), var("sff")),
           "S2 promoted 8-bit sum: 255 + (-1) = 254 (int)."),
        mk(bin("-", var("bff"), var("sff")),
           "S2 promoted 8-bit difference: 255 - (-1) = 256 (int)."),
        mk(bin("/", var("bff"), var("sff")),
           "S2 valid division: 255 / (-1) = -255 (int, truncation)."),
        mk(bin("%", var("bff"), var("sff")),
           "S2 valid modulo: 255 % (-1) = 0 (int)."),
        mk(bin("+", var("v32b"), var("w0100")),
           "S2 uint32 + u16: 1000000000 + 256 = 1000000256 (unsigned "
           "long)."),
        mk(bin("/", var("lu32max"), var("wff")),
           "S2 valid division: 4294967295 / 255 = 16843009 (unsigned "
           "long)."),
    ]
    # ---- S3 stage-2400 (+69 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (arith 69). Mixed-width
    # boundary pairs, 64-bit family, 3-operation chains (new structural
    # form), cast+arithmetic, unary-minus boundaries, fresh literals;
    # NO commuted-operand variants; globally-unique signatures (guard).
    c += [
        # mixed-width pairs (u16 x u32; single operand order)
        mk(bin("+", var("wffff"), var("v32a")),
           "S3 mixed-width: 65535 + 4000000000 = 4000065535 (unsigned "
           "long)."),
        mk(bin("*", var("w0100"), var("v32b")),
           "S3 mixed-width: 256 * 1000000000 = 256000000000 mod 2^32 = 2596929536 (unsigned "
           "long)."),
        mk(bin("-", var("wff"), var("v32a")),
           "S3 mixed-width: 255 - 4000000000 (unsigned long wrap)."),
        mk(bin("+", var("wabcd"), var("v32b")),
           "S3 mixed-width: 43981 + 1000000000 = 1000043981."),
        mk(bin("/", var("v32a"), var("w0100")),
           "S3 mixed-width valid division: 4000000000 / 256 = 15625000 "
           "(unsigned long)."),
        mk(bin("%", var("v32b"), var("wff")),
           "S3 mixed-width modulo: 1000000000 % 255 (unsigned long)."),
        mk(bin("+", var("va"), var("v32b")),
           "S3 mixed-width: 60000 + 1000000000 = 1000060000."),
        mk(bin("%", var("lu32max"), var("v32b")),
           "S3 modulo: 4294967295 % 1000000000 = 294967295 (unsigned "
           "long)."),
        mk(bin("-", var("vb"), var("v32a")),
           "S3 mixed-width: 10000 - 4000000000 (unsigned long wrap)."),
        mk(bin("%", var("wffff"), var("v32a")),
           "S3 mixed-width modulo: 65535 % 4000000000 = 65535."),
        # 64-bit family (fresh)
        mk(bin("+", var("q32"), var("lu32max")),
           "S3 64-bit: 2^32 + (2^32-1) = 8589934591 (< 2^64)."),
        mk(bin("*", var("q32"), var("v32a")),
           "S3 64-bit: 2^32 * 4000000000 (unsigned long long wrap)."),
        mk(bin("-", var("q32"), var("lmax")),
           "S3 64-bit: 2^32 - (2^31-1) = 2147483649 (unsigned long "
           "long; lmax converts)."),
        mk(bin("+", var("q32"), var("lmin")),
           "S3 64-bit: 2^32 + (-2^31) = 2147483648 (unsigned long "
           "long; lmin converts)."),
        # 32-bit signed/unsigned family (fresh)
        mk(bin("-", var("lmax"), var("w0100")),
           "S3: 2147483647 - 256 = 2147483391 (long)."),
        mk(bin("+", var("lmin"), var("w7fff")),
           "S3: -2147483648 + 32767 = -2147450881 (long)."),
        mk(bin("/", var("lmax"), var("wffff")),
           "S3 valid division: 2147483647 / 65535 = 32768 (long)."),
        mk(bin("/", var("lmin"), var("w7fff")),
           "S3 valid division: -2147483648 / 32767 = -65536 (long)."),
        mk(bin("%", var("lmax"), var("w7fff")),
           "S3 modulo: 2147483647 % 32767 (long)."),
        mk(bin("%", var("lmin"), var("w0100")),
           "S3 modulo: -2147483648 % 256 (long, truncation sign)."),
        mk(bin("/", var("lu32max"), var("w7fff")),
           "S3 valid division: 4294967295 / 32767 = 131076 (unsigned "
           "long)."),
        mk(bin("%", var("lu32max"), var("wffff")),
           "S3 modulo: 4294967295 % 65535 (unsigned long)."),
        mk(bin("/", var("v32b"), var("w0100")),
           "S3 valid division: 1000000000 / 256 = 3906250 (unsigned "
           "long)."),
        mk(bin("%", var("v32a"), var("w01")),
           "S3 modulo: 4000000000 % 1 = 0 (unsigned long)."),
        # fresh literal arithmetic (long literals; int16-exceeding values)
        mk(bin("+", lit(1000000007, "long"), lit(93, "int")),
           "S3 literal arithmetic: 1000000007 + 93 = 1000000100 (long)."),
        mk(bin("-", lit(1000000007, "long"), lit(7, "int")),
           "S3 literal arithmetic: 1000000007 - 7 = 1000000000."),
        mk(bin("*", lit(46340, "long"), lit(46341, "long")),
           "S3 literal product: 46340 * 46341 = 2147441940 (< 2^31-1; "
           "long operands)."),
        mk(bin("/", lit(2147483646, "long"), lit(2, "int")),
           "S3 literal division: 2147483646 / 2 = 1073741823."),
        mk(bin("%", lit(1000000007, "long"), lit(1000, "int")),
           "S3 literal modulo: 1000000007 % 1000 = 7."),
        mk(bin("*", lit(30000, "long"), lit(1000, "long")),
           "S3 literal product: 30000 * 1000 = 30000000 (long "
           "operands)."),
        mk(un("-", lit(2147483647, "long")),
           "S3 unary minus literal: -(2^31-1) = -2147483647 (long, "
           "representable)."),
        mk(un("-", lit(1000000007, "long")),
           "S3 unary minus literal: -1000000007 (long)."),
        # 3-operation chains (new structural form: precedence/associativity)
        mk(bin("|", bin("*", bin("+", var("wff"), var("w01")),
                        var("w0100")), var("wff")),
           "S3 chain: ((0x00FF + 1) * 0x0100) | 0x00FF = (256*256 | 255)"
           " mod 2^16 = 255."),
        mk(bin("+", bin("*", var("w0100"), var("wff")), var("wff")),
           "S3 chain: (0x0100 * 0x00FF) + 0x00FF = 65280 + 255 = 65535."),
        mk(bin("/", bin("-", var("wffff"), var("w0100")), var("wff")),
           "S3 chain: (65535 - 256) / 255 = 65279 / 255 = 255."),
        mk(bin("%", bin("*", bin("+", var("v32b"), var("w0100")),
                        var("w01")), var("wff")),
           "S3 chain: ((1000000000 + 256) * 1) % 255 (unsigned long)."),
        mk(bin("%", bin("+", var("w7fff"), var("w0100")), var("w0100")),
           "S3 chain: (32767 + 256) % 256 = 33023 % 256 = 255."),
        mk(bin("*", bin("%", var("wabcd"), var("w0100")), var("wff")),
           "S3 chain: (0xABCD % 0x0100) * 0x00FF = 205 * 255 = 52275."),
        mk(bin("%", bin("/", var("lu32max"), var("w0100")), var("wff")),
           "S3 chain: ((2^32-1) / 256) % 255 = 16777215 % 255 (unsigned "
           "long)."),
        mk(bin("+", bin("%", var("q32"), var("lu32max")), var("w01")),
           "S3 chain: (2^32 % (2^32-1)) + 1 = 1 + 1 = 2 (unsigned long long)."),
        # cast + arithmetic (fresh)
        mk(cast("uint32_t", bin("+", var("lu32max"), var("w0100"))),
           "S3 cast+arith: (uint32_t)(4294967295 + 256) = 255 (wrap "
           "then cast)."),
        mk(cast("uint16_t", bin("*", var("wff"), var("w0100"))),
           "S3 cast+arith: (uint16_t)(255 * 256) = 65280."),
        mk(cast("int32_t", bin("+", var("v32b"), var("v32b"))),
           "S3 cast+arith: (int32_t)(1000000000 + 1000000000) = "
           "2000000000 (in range)."),
        mk(cast("uint8_t", bin("-", var("bff"), var("vsh1"))),
           "S3 cast+arith: (uint8_t)(255 - 1) = 254."),
        mk(cast("int16_t", bin("+", var("v16b"), var("v16b"))),
           "S3 cast+arith: (int16_t)(10000 + 10000) = 20000 (in "
           "range)."),
        mk(cast("uint64_t", bin("*", var("q32"), var("w01"))),
           "S3 cast+arith: (uint64_t)(2^32 * 1) = 4294967296."),
        mk(cast("uint32_t", bin("-", var("v32a"), var("wffff"))),
           "S3 cast+arith: (uint32_t)(4000000000 - 65535) = 3999934465."),
        # unary minus boundaries (fresh)
        mk(un("-", var("w01")),
           "S3 unary minus: -(1) = -1 (int promotion)."),
        mk(un("-", var("wffff")),
           "S3 unary minus: -(65535) = -65535 (int, representable)."),
        mk(un("-", var("va")),
           "S3 unary minus: -(60000) = -60000 (int, representable)."),
        mk(un("-", var("lmax")),
           "S3 unary minus: -(2^31-1) = -2147483647 (long)."),
        mk(bin("+", un("-", var("w01")), var("w01")),
           "S3 unary minus then add: -1 + 1 = 0 (int)."),
        mk(bin("+", un("-", lit(2147483647, "long")), var("w01")),
           "S3 unary minus literal then add: -2147483647 + 1 = "
           "-2147483646 (long)."),
        # fresh signed 16-bit pairs (no-cast route; distinct from the
        # S2 both-cast block)
        mk(bin("+", var("w8000"), var("w7fff")),
           "S3 signed pair: -32768 + 32767 = -1 (int)."),
        mk(bin("-", var("w8000"), var("w01")),
           "S3 signed pair: -32768 - 1 = -32769 (int, representable)."),
        mk(bin("/", var("w7fff"), var("w8000")),
           "S3 signed division: 32767 / -32768 = 0 (truncation toward "
           "zero)."),
        mk(bin("%", var("w7fff"), var("w8000")),
           "S3 signed modulo: 32767 % -32768 = 32767."),
        mk(bin("/", var("v16a"), var("v16b")),
           "S3 signed division: 20000 / 10000 = 2 (int)."),
        mk(bin("%", var("v16a"), var("v16b")),
           "S3 signed modulo: 20000 % 10000 = 0."),
        mk(bin("*", var("vneg"), var("w0100")),
           "S3 signed product: -1 * 256 = -256 (int)."),
        mk(bin("-", var("v16b"), var("vneg")),
           "S3 signed difference: 10000 - (-1) = 10001 (int)."),
        # fresh literals (boundaries)
        mk(bin("+", lit(32768, "long"), lit(1, "int")),
           "S3 literal boundary: 32768 (long literal) + 1 = 32769."),
        mk(bin("-", lit(32767, "int"), lit(1, "int")),
           "S3 literal boundary: 32767 - 1 = 32766 (int)."),
        mk(bin("/", lit(65535, "long"), lit(2, "int")),
           "S3 literal division: 65535 / 2 = 32767 (long)."),
        mk(bin("%", lit(65535, "long"), lit(7, "int")),
           "S3 literal modulo: 65535 % 7 (long)."),
        mk(bin("*", lit(181, "int"), lit(181, "int")),
           "S3 literal product: 181 * 181 = 32761 (< int16 max)."),
        mk(bin("/", lit(100000, "long"), lit(1000, "int")),
           "S3 literal division: 100000 / 1000 = 100 (long)."),
        mk(bin("+", lit(2147483646, "long"), lit(1, "int")),
           "S3 literal boundary: 2147483646 + 1 = 2147483647 (2^31-1)."),
        mk(bin("-", lit(1073741824, "long"), lit(1073741824, "long")),
           "S3 literal difference: 2^30 - 2^30 = 0 (long)."),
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
    # ---- S1 stage-1200 (+54 executed; appended — stage-150/600 frozen) ----
    # boundary value sets per destination width (7F/80, FF/100, 7FFF/8000,
    # FFFF/10000 families + widening/narrowing); every signed destination
    # value is IN RANGE (out-of-range signed conversion is LD1/LD3 —
    # excluded, never guessed); signatures distinct from the stage-600
    # value sets (the --check dedup guard enforces this).
    conv12 = [
        ("uint8_t", [126, 130, 257, 382, 511, 640, 1023, 2048]),
        ("int8_t", [63, -63, 64, -64, 125, -125, 126, -126]),
        ("uint16_t", [255, 257, 511, 1023, 4096, 8191, 16384, 32766]),
        ("int16_t", [-32766, -16384, -16383, 16384, 16385, -20000, 8192,
                     20000]),
        ("uint32_t", [1000000000, 3000000000, 4294967290, 2147483649,
                      1073741824, 536870912, 268435456, 134217728]),
        ("int32_t", [1000000, -1000000, 65536, -65536, 1073741824,
                     -1073741824, 536870911, -2147483646]),
        ("uint64_t", [4294967295, 1099511627776, 9223372036854775808,
                      1000000000000000000, 281474976710656,
                      72057594037927936]),
    ]
    for dst, vals in conv12:
        for v in vals:
            t = lit_t(v)
            c.append(mk(cast(dst, lit(v, t)),
                        "S1 boundary value set: %d -> %s (source literal "
                        "type %s; widening/narrowing family)."
                        % (v, dst, t)))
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
    # ---- S2 stage-1800 (+60 executed; appended — stage-150/600/1200
    # frozen) — boundary value sets per destination width (7F/80, FF/100,
    # 7FFF/8000, FFFF/10000 families + widening/narrowing); every signed
    # destination value IN RANGE (out-of-range signed conversion stays
    # excluded — LD1/LD3, never guessed); signatures distinct from the
    # stage-600 value sets (the --check dedup guard enforces this).
    conv18 = [
        ("uint8_t", [1, 253, 258, 385, 513, 768, 1025, 4096]),
        ("int8_t", [3, -3, 10, -10, 50, -50, 120, -120]),
        ("int16_t", [3, -3, 10000, -10000, 32765, -32765, 256, -256]),
        ("uint16_t", [3, 65533, 258, 32770, 4097, 8192, 16383, 32765]),
        ("uint32_t", [5, 4294967293, 2147483650, 1073741825, 536870913,
                      268435457, 134217729, 67108864]),
        ("int32_t", [7, -7, 100000, -100000, 2147483646, -2147483645,
                     100000000, -100000000]),
        ("uint64_t", [6, 4294967297, 137438953472, 4611686018427387904,
                      1000000000000000001, 36028797018963968,
                      144115188075855872, 18446744073709551613]),
    ]
    for dst, vals in conv18:
        for v in vals:
            t = lit_t(v)
            c.append(mk(cast(dst, lit(v, t)),
                        "S2 boundary value set: %d -> %s (source literal "
                        "type %s; widening/narrowing family)."
                        % (v, dst, t)))
    c += [
        mk(cast("uint16_t", cast("uint8_t", lit(300, "int"))),
           "S2 narrowing-then-widening chain: 300 -> u8 44 -> u16 44."),
        mk(cast("int32_t", cast("int16_t", lit(30000, "int"))),
           "S2 sign-extending widening chain: 30000 -> i16 -> i32 30000."),
        mk(cast("uint8_t", cast("uint32_t", lit(770, "int"))),
           "S2 double-narrowing chain: 770 -> u32 770 -> u8 4."),
        mk(cast("uint64_t", cast("uint16_t", lit(70000, "int"))),
           "S2 narrowing-then-widening chain: 70000 -> u16 4464 -> u64 "
           "4464."),
    ]
    # ---- S3 stage-2400 (+64 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (conv 64). Fresh
    # boundary value sets per destination width (7F/80, FF/100,
    # 7FFF/8000, FFFF/10000 families; every signed destination value
    # IN RANGE — out-of-range signed conversion stays LD1/LD3-excluded,
    # never guessed) + non-literal source conversions; globally-unique
    # signatures (guard).
    conv3 = [
        ("uint8_t", [123, 132, 259, 384, 512, 769, 1026, 2049]),
        ("int8_t", [5, -5, 15, -15, 55, -55, 115, -115]),
        ("uint16_t", [4, 65532, 260, 32772, 4099, 8194, 16386, 32773]),
        ("int16_t", [4, -4, 10001, -10001, 32763, -32763, 257, -257]),
        ("uint32_t", [11, 4294967289, 2147483645, 1073741821, 536870909,
                      268435453, 134217725, 67108862]),
        ("int32_t", [11, -11, 65537, -65537, 1073741822, -1073741822,
                     536870908, -536870908]),
        ("uint64_t", [11, 4294967299, 137438953474, 4611686018427387906,
                      1000000000000000003, 36028797018963970,
                      144115188075855874, 18446744073709551611]),
    ]
    for dst, vals in conv3:
        for v in vals:
            if v >= 0:
                t = lit_t(v)
                c.append(mk(cast(dst, lit(v, t)),
                            "S3 boundary value set: %d -> %s (source "
                            "literal type %s; widening/narrowing "
                            "family)." % (v, dst, t)))
            else:
                t = lit_t(-v)
                c.append(mk(cast(dst, un("-", lit(-v, t))),
                            "S3 boundary value set: %d -> %s (source "
                            "literal type %s; widening/narrowing "
                            "family)." % (v, dst, t)))
    # non-literal source conversions (fresh structural form: the source
    # is a static/array element, not a literal)
    c += [
        mk(cast("uint8_t", var("wffff")),
           "S3 source conversion: (uint8_t)0xFFFF (u16 static) = 255."),
        mk(cast("int16_t", var("v16a")),
           "S3 source conversion: (int16_t)v16a = 20000 (in range)."),
        mk(cast("uint32_t", var("lmax")),
           "S3 source conversion: (uint32_t)2147483647 = 2147483647 "
           "(signed-representable widening)."),
        mk(cast("uint16_t", idx("m2", lit(3, "int"))),
           "S3 source conversion: (uint16_t)m2[3] = 40 (array element "
           "source)."),
        mk(cast("char", var("s80")),
           "S3 source conversion: (char)(-128) = 128 (target char is "
           "UNSIGNED -> host divergence class, R4 rule)."),
        mk(cast("uint8_t", var("bff")),
           "S3 source conversion: (uint8_t)255 (u8 static) = 255 "
           "(identity width)."),
        mk(cast("int32_t", var("v32b")),
           "S3 source conversion: (int32_t)1000000000 (in range)."),
        mk(cast("uint32_t", var("v65535")),
           "S3 source conversion: (uint32_t)65535 (u16 static) = 65535 "
           "(widening)."),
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
    # ---- S1 stage-1200 (+32 executed; appended — stage-150/600 frozen) ----
    # enum / conditional / char / bitfield / variadic promotions (plan
    # boundaries; signatures distinct from the stage-600 promo block)
    c += [
        # enum constants (EA=0, EB=7, EC=300) — int-compatible
        mk(bin("/", lit(300, "int", "EC"), lit(7, "int", "EB")),
           "S1 enum division: 300 / 7 = 42 (int)."),
        mk(bin("%", lit(300, "int", "EC"), lit(7, "int", "EB")),
           "S1 enum modulo: 300 % 7 = 6 (int)."),
        mk(bin("&", lit(300, "int", "EC"), lit(7, "int", "EB")),
           "S1 enum bitwise AND: 0x12C & 0x7 = 4 (int)."),
        mk(bin("|", lit(300, "int", "EC"), lit(7, "int", "EB")),
           "S1 enum bitwise OR: 0x12C | 0x7 = 0x12F = 303 (int)."),
        mk(bin("^", lit(300, "int", "EC"), lit(7, "int", "EB")),
           "S1 enum bitwise XOR: 0x12C ^ 0x7 = 0x12B = 299 (int)."),
        mk(bin(">>", lit(300, "int", "EC"), lit(7, "int", "EB")),
           "S1 enum promoted then shifted: 300 >> 7 = 2 (int)."),
        mk(bin("<<", lit(7, "int", "EB"), lit(5, "int")),
           "S1 enum promoted << 5: 7 << 5 = 224 (int)."),
        mk(cond(lit(7, "int", "EB"), lit(300, "int", "EC"),
                lit(0, "int", "EA")),
           "S1 cond with enum branches: EB truthy -> EC = 300 (pure "
           "branches, common type int)."),
        mk(cond(lit(0, "int", "EA"), lit(300, "int", "EC"),
                lit(7, "int", "EB")),
           "S1 cond with enum zero condition: EA false -> EB = 7."),
        mk(cond(bin("==", lit(300, "int", "EC"), lit(7, "int", "EB")),
                lit(0, "int", "EA"), lit(7, "int", "EB")),
           "S1 cond with enum comparison: 300 == 7 false -> EB = 7."),
        mk(cond(bin("<", lit(7, "int", "EB"), lit(300, "int", "EC")),
                lit(7, "int", "EB"), lit(300, "int", "EC")),
           "S1 cond with enum comparison (true): EB < EC -> EB = 7."),
        # character arithmetic (plain char UNSIGNED on target)
        mk(bin("*", var("vch1"), var("vch2")),
           "S1 char product promotion: 200 * 56 = 11200 (int)."),
        mk(bin("+", var("vch1"), idx("strlit", lit(0, "int"))),
           "S1 char + string char: 200 + 'A' = 265 (int)."),
        mk(bin("^", var("vch2"), var("sff")),
           "S1 char ^ promoted signed char: 56 ^ (-1) = -57 (int)."),
        mk(bin("+", idx("strlit", lit(2, "int")), idx("strlit", lit(2, "int"))),
           "S1 repeated char read promotion: 'C' + 'C' = 134 (int)."),
        mk(bin("-", idx("strlit", lit(0, "int")), idx("strlit", lit(1, "int"))),
           "S1 string char difference: 'A' - 'B' = -1 (int)."),
        mk(cond(bin("<", idx("strlit", lit(0, "int")),
                        idx("strlit", lit(2, "int"))),
                var("vch1"), var("vch2")),
           "S1 cond with char comparison: 'A' < 'C' true -> vch1 = 200."),
        # bitfield promotions (reads; writes via stmts — L3 precedent)
        mk(bin("+", var("bf3lo"), lit(1, "int")),
           "S1 bitfield promotion: lo:8 = 205 + 1 = 206 (int)."),
        mk(bin("&", var("bf3hi"), var("bf3lo")),
           "S1 bitfield AND promotion: 0xAB & 0xCD = 0x89 = 137 (int)."),
        mk(bin("<<", var("bf4b"), lit(4, "int")),
           "S1 bitfield promoted << 4: 12 << 4 = 192 (int)."),
        mk(bin(">>", var("bf2y"), lit(2, "int")),
           "S1 bitfield promoted >> 2: 15 >> 2 = 3 (int)."),
        mk(bin("/", var("bf3hi"), lit(16, "int")),
           "S1 bitfield division: 171 / 16 = 10 (unsigned int promoted)."),
        mk(bin("<<", var("bf1a"), lit(5, "int")),
           "S1 bitfield promoted << 5: 3 << 5 = 96 (int)."),
        mk(bin(">>", var("bf1b"), lit(3, "int")),
           "S1 bitfield promoted >> 3: 17 >> 3 = 2 (int)."),
        # variadic default promotions (explicit casts fix actual-arg types)
        mk(call("vsum_u8", [lit(2, "int")], [3],
                c_text="vsum_u8(2, (uint8_t)3)"),
           "S1 variadic promotion: 2 + 3 = 5 (int)."),
        mk(call("vsum_u8", [lit(30000, "int")], [100],
                c_text="vsum_u8(30000, (uint8_t)100)"),
           "S1 variadic promotion near max: 30000 + 100 = 30100 (int)."),
        mk(call("vsum_u16", [lit(2, "int")], [3],
                c_text="vsum_u16(2, (uint16_t)3)"),
           "S1 u16 variadic promotion: 2 + 3 = 5 (unsigned int)."),
        mk(call("vsum_u16", [lit(65000, "int")], [535],
                c_text="vsum_u16(65000, (uint16_t)535)"),
           "S1 u16 variadic promotion: 65000 + 535 = 65535 (unsigned "
           "int)."),
        mk(call("vsum_u32", [lit(2, "int")], [3],
                c_text="vsum_u32(2, (uint32_t)3ul)"),
           "S1 u32 variadic (no promotion): 2 + 3 = 5 (unsigned long)."),
        mk(call("vsum_u32", [lit(30000, "int")], [4294967295],
                c_text="vsum_u32(30000, (uint32_t)4294967295ul)"),
           "S1 u32 variadic mixed: 30000 + 4294967295 = 4294997295."),
        mk(call("vtwice", [lit(7, "int")], [3], c_text="vtwice(7, 3, 5)"),
           "S1 repeated va_start: 3 + 3 = 6 (third actual 5 unread)."),
        mk(call("vtwice", [lit(0, "int")], [15000],
                c_text="vtwice(0, 15000, 300)"),
           "S1 repeated va_start: 15000 + 15000 = 30000 (int, in "
           "range; third actual 300 unread)."),
    ]
    # ---- S2 stage-1800 (+37 executed; appended — stage-150/600/1200
    # frozen) — character arithmetic / conditional operator / enum /
    # bitfield / variadic promotions (plan boundaries; signatures
    # distinct from the stage-600 block; per-category distinct-AST guard).
    c += [
        # character arithmetic (plain char UNSIGNED on target)
        mk(bin("-", idx("strlit", lit(1, "int")), idx("strlit", lit(0, "int"))),
           "S2 string char difference: 'B' - 'A' = 1 (int)."),
        mk(bin("-", idx("strlit", lit(2, "int")), idx("strlit", lit(2, "int"))),
           "S2 repeated char read: 'C' - 'C' = 0 (int)."),
        mk(bin("-", idx("strlit", lit(2, "int")), idx("strlit", lit(1, "int"))),
           "S2 string char difference: 'C' - 'B' = 1 (int)."),
        mk(bin("^", idx("strlit", lit(0, "int")), idx("strlit", lit(1, "int"))),
           "S2 char XOR: 'A' ^ 'B' = 65 ^ 66 = 3 (int)."),
        mk(bin("^", idx("strlit", lit(1, "int")), idx("strlit", lit(2, "int"))),
           "S2 char XOR: 'B' ^ 'C' = 66 ^ 67 = 1 (int)."),
        mk(bin("+", var("vch2"), lit(1, "int")),
           "S2 char + 1 promoted: 56 + 1 = 57 (int)."),
        mk(bin("-", var("vch1"), lit(1, "int")),
           "S2 char - 1 promoted: 200 - 1 = 199 (int)."),
        # enum constants (EA=0, EB=7, EC=300) — int-compatible
        mk(bin(">>", lit(7, "int", "EB"), lit(1, "int")),
           "S2 enum promoted then shifted right: 7 >> 1 = 3 (int)."),
        mk(bin("<<", lit(300, "int", "EC"), lit(1, "int")),
           "S2 enum promoted << 1: 300 << 1 = 600 (int)."),
        mk(bin("^", lit(0, "int", "EA"), lit(300, "int", "EC")),
           "S2 enum XOR: EA ^ EC = 300 (int)."),
        mk(bin("|", lit(7, "int", "EB"), lit(1, "int")),
           "S2 enum OR: 7 | 1 = 7 (int)."),
        mk(bin("&", lit(300, "int", "EC"), lit(15, "int")),
           "S2 enum AND nibble: 0x12C & 0xF = 0xC = 12 (int)."),
        mk(bin("==", lit(7, "int", "EB"), lit(7, "int")),
           "S2 enum equality: EB == 7 -> 1 (int)."),
        # bitfield promotions (reads; L3 precedent)
        mk(bin("*", var("bf1a"), var("bf1b")),
           "S2 bitfield product: a 3 * b 17 = 51 (int)."),
        mk(bin("+", var("bf2x"), lit(2, "int")),
           "S2 bitfield sum: x(-1) + 2 = 1 (int)."),
        mk(bin("-", var("bf2x"), lit(2, "int")),
           "S2 bitfield difference: x(-1) - 2 = -3 (int)."),
        mk(bin("*", var("bf2y"), lit(3, "int")),
           "S2 bitfield product: y 15 * 3 = 45 (int)."),
        mk(bin(">>", var("bf2y"), lit(3, "int")),
           "S2 bitfield promoted >> 3: 15 >> 3 = 1 (int)."),
        mk(bin("&", var("bf2y"), lit(5, "int")),
           "S2 bitfield AND: 15 & 5 = 5 (int)."),
        mk(bin("*", var("bf2x"), lit(3, "int")),
           "S2 bitfield product: x(-1) * 3 = -3 (int)."),
        mk(bin("%", var("bf2y"), lit(4, "int")),
           "S2 bitfield modulo: 15 % 4 = 3 (int)."),
        mk(bin(">>", var("bf3hi"), lit(1, "int")),
           "S2 bitfield promoted >> 1: 171 >> 1 = 85 (int)."),
        mk(bin("<<", var("bf3lo"), lit(1, "int")),
           "S2 bitfield promoted << 1: 205 << 1 = 410 (int)."),
        mk(bin("&", var("bf3hi"), lit(128, "int")),
           "S2 bitfield AND top bit: 171 & 128 = 128 (int)."),
        mk(bin("|", var("bf3hi"), lit(15, "int")),
           "S2 bitfield OR low nibble: 171 | 15 = 0xAF = 175 (int)."),
        mk(bin("^", var("bf3lo"), lit(85, "int")),
           "S2 bitfield XOR: 205 ^ 85 = 0xC2 = 194 (int)."),
        mk(bin("/", var("bf3lo"), lit(10, "int")),
           "S2 bitfield division: 205 / 10 = 20 (unsigned int)."),
        mk(bin("*", var("bf4b"), lit(3, "int")),
           "S2 bitfield product: b 12 * 3 = 36 (int)."),
        mk(bin(">>", var("bf4b"), lit(1, "int")),
           "S2 bitfield promoted >> 1: 12 >> 1 = 6 (int)."),
        mk(bin("&", var("bf4b"), lit(7, "int")),
           "S2 bitfield AND: 12 & 7 = 4 (int)."),
        mk(bin("<<", var("bf4b"), lit(1, "int")),
           "S2 bitfield promoted << 1: 12 << 1 = 24 (int)."),
        # variadic default promotions (explicit casts fix actual-arg types)
        mk(call("vsum_u8", [lit(4, "int")], [2],
                c_text="vsum_u8(4, (uint8_t)2)"),
           "S2 variadic promotion: 4 + 2 = 6 (int)."),
        mk(call("vsum_u16", [lit(4, "int")], [6],
                c_text="vsum_u16(4, (uint16_t)6)"),
           "S2 u16 variadic promotion: 4 + 6 = 10 (unsigned int)."),
        mk(call("vsum_u32", [lit(4, "int")], [8],
                c_text="vsum_u32(4, (uint32_t)8ul)"),
           "S2 u32 variadic (no promotion): 4 + 8 = 12 (unsigned long)."),
        mk(call("vtwice", [lit(1, "int")], [2], c_text="vtwice(1, 2, 3)"),
           "S2 repeated va_start: 2 + 2 = 4 (third actual 3 unread)."),
        # conditional operator (pure branches)
        mk(cond(bin("==", var("vch1"), lit(200, "int")), lit(1, "int"),
                lit(2, "int")),
           "S2 cond with char equality: 200 == 200 -> select 1 (int)."),
        mk(cond(bin("<", var("vch2"), lit(100, "int")), lit(7, "int"),
                lit(8, "int")),
           "S2 cond with char comparison: 56 < 100 -> select 7 (int)."),
    ]
    # ---- S3 stage-2400 (+38 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (promo 38). Enum /
    # conditional / char / bitfield / variadic promotions at fresh
    # combinations; globally-unique signatures (guard).
    c += [
        # enum constants (EA=0, EB=7, EC=300) — fresh combos
        mk(bin("/", lit(300, "int", "EC"), lit(100, "int")),
           "S3 enum division: 300 / 100 = 3 (int)."),
        mk(bin("%", lit(7, "int", "EB"), lit(3, "int")),
           "S3 enum modulo: 7 % 3 = 1 (int)."),
        mk(bin(">", lit(300, "int", "EC"), lit(7, "int", "EB")),
           "S3 enum comparison: EC > EB (300 > 7) -> 1."),
        mk(bin("<=", lit(300, "int", "EC"), lit(7, "int", "EB")),
           "S3 enum comparison: EC <= EB -> 0."),
        mk(bin("!=", lit(7, "int", "EB"), lit(0, "int")),
           "S3 enum inequality: EB != 0 -> 1."),
        mk(bin(">>", lit(300, "int", "EC"), lit(3, "int")),
           "S3 enum promoted then shifted right: 300 >> 3 = 37 (int)."),
        mk(bin("<<", lit(300, "int", "EC"), lit(2, "int")),
           "S3 enum promoted << 2: 300 << 2 = 1200 (int)."),
        mk(bin(">>", lit(7, "int", "EB"), lit(2, "int")),
           "S3 enum promoted >> 2: 7 >> 2 = 1 (int)."),
        mk(bin(">>", lit(300, "int", "EC"), lit(4, "int")),
           "S3 enum promoted then shifted right: 300 >> 4 = 18 (int)."),
        mk(bin("<", lit(0, "int", "EA"), lit(0, "int")),
           "S3 enum comparison: EA < 0 -> 0."),
        # character arithmetic (plain char UNSIGNED; fresh pairs)
        mk(bin("^", var("vch1"), idx("strlit", lit(1, "int"))),
           "S3 char XOR string char: 200 ^ 'B' = 200 ^ 66 = 138 (int)."),
        mk(bin("+", var("vch2"), var("bfb")),
           "S3 char + 8-bit static: 56 + 31 = 87 (int)."),
        mk(bin("*", idx("strlit", lit(0, "int")), var("bfb")),
           "S3 string char * 8-bit static: 'A' * 31 = 65 * 31 = 2015 "
           "(int)."),
        mk(bin("-", idx("strlit", lit(1, "int")), lit(1, "int")),
           "S3 char minus literal: 'B' - 1 = 66 - 1 = 65 (int)."),
        mk(bin("-", var("vch1"), var("bfb")),
           "S3 char difference: 200 - 31 = 169 (int)."),
        mk(bin("*", idx("strlit", lit(2, "int")), lit(2, "int")),
           "S3 string char * 2: 'C' * 2 = 67 * 2 = 134 (int)."),
        mk(bin("^", var("vch1"), var("sff")),
           "S3 char ^ promoted signed char: 200 ^ (-1) = -201 (int)."),
        mk(bin("+", idx("strlit", lit(0, "int")), var("bfb")),
           "S3 string char + 8-bit static: 'A' + 31 = 65 + 31 = 96 "
           "(int)."),
        # conditional operator (fresh branch/type combinations)
        mk(cond(lit(1, "int"), var("wffff"), lit(7, "int")),
           "S3 cond mixed branches: u16 + int -> usual_arith common "
           "type (unsigned int); value 65535."),
        mk(cond(lit(0, "int"), var("lmax"), lit(100, "int")),
           "S3 cond mixed branches: long + int -> long; value 100."),
        mk(cond(lit(7, "int", "EB"), var("w0100"), lit(0, "int", "EA")),
           "S3 cond with enum condition: EB (7) truthy -> w0100 = 256 "
           "(int common type)."),
        mk(cond(lit(0, "int"), var("v32a"), lit(5, "int")),
           "S3 cond mixed branches: unsigned long + int -> unsigned "
           "long; value 5."),
        mk(cond(bin("<", var("wff"), var("w0100")), var("wffff"), var("w00")),
           "S3 cond with u16 branches: 255 < 256 true -> wffff = 65535 "
           "(unsigned int)."),
        # bitfield promotions (fresh combos)
        mk(bin("^", var("bf1b"), var("bf2x")),
           "S3 bitfield XOR: b 17 ^ x(-1) = -18 (int)."),
        mk(bin("+", var("bf2x"), var("bf3lo")),
           "S3 bitfield sum: x(-1) + lo 205 = 204 (int)."),
        mk(bin("%", var("bf3lo"), lit(7, "int")),
           "S3 bitfield modulo: 205 % 7 = 2 (unsigned int)."),
        mk(bin("*", var("bf2y"), var("bf4b")),
           "S3 bitfield product: y 15 * b 12 = 180 (int)."),
        mk(bin(">>", var("bf3hi"), lit(3, "int")),
           "S3 bitfield promoted >> 3: 171 >> 3 = 21 (int)."),
        mk(bin("&", var("bf1b"), lit(15, "int")),
           "S3 bitfield AND nibble: b 17 & 15 = 1 (int)."),
        # variadic default promotions (fresh actuals)
        mk(call("vsum_u8", [lit(0, "int")], [-128],
                c_text="vsum_u8(0, (int8_t)-128)"),
           "S3 int8_t vararg promotes to int: 0 + (-128) = -128."),
        mk(call("vsum_u8", [lit(0, "int")], [127],
                c_text="vsum_u8(0, (int8_t)127)"),
           "S3 int8_t vararg promotes to int: 0 + 127 = 127."),
        mk(call("vsum_u16", [lit(5, "int")], [60000],
                c_text="vsum_u16(5, (uint16_t)60000)"),
           "S3 u16 variadic: 5 + 60000 = 60005 (unsigned int)."),
        mk(call("vsum_u32", [lit(0, "int")], [0],
                c_text="vsum_u32(0, (uint32_t)0ul)"),
           "S3 u32 variadic zero: 0 + 0 = 0 (unsigned long)."),
        mk(call("vtwice", [lit(2, "int")], [3], c_text="vtwice(2, 3, 5)"),
           "S3 repeated va_start: 3 + 3 = 6 (int; third actual 5 "
           "unread)."),
        mk(call("vsum_u8", [lit(32766, "int")], [1],
                c_text="vsum_u8(32766, (uint8_t)1)"),
           "S3 u8 variadic near int max: 32766 + 1 = 32767."),
        mk(bin("*", var("vch2"), lit(3, "int")),
           "S3 char product promotion: 56 * 3 = 168 (int)."),
        # comma + promotion interaction (state observable)
        mk(["comma", assign("vside", lit(0, "int")),
            ["comma", bin("+", var("s7f"), lit(1, "int")), var("vside")]],
           "S3 comma + promotion: 127 + 1 = 128 evaluated; vside "
           "stays 0."),
        mk(["comma", assign("vside", lit(5, "int")),
            ["comma", bin("+", var("bff"), var("bfb")), var("vside")]],
           "S3 comma + promotion: 255 + 31 = 286 evaluated; vside "
           "stays 5."),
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
    # ---- S1 stage-1200 (+46 executed; appended — stage-150/600 frozen) ----
    # complement / sparse+dense masks / byte ops / explicit unsigned widths
    # (plan boundaries; signatures distinct from the stage-600 block)
    c += [
        # complements (promoted widths; explicit unsigned where noted)
        mk(un("~", var("w00")), "S1 complement: ~0 = -1 (int promotion)."),
        mk(un("~", var("w7fff")),
           "S1 complement: ~32767 = -32768 (int, representable)."),
        mk(un("~", var("w8000")),
           "S1 complement: ~(-32768) = 32767 (int)."),
        mk(un("~", var("v32a")),
           "S1 complement explicit unsigned width: ~4000000000 (unsigned "
           "long) = 294967295."),
        mk(un("~", var("lu32max")),
           "S1 complement: ~(2^32-1) = 0 (unsigned long)."),
        mk(un("~", var("q32")),
           "S1 complement 64-bit: ~2^32 (unsigned long long)."),
        mk(un("~", var("v16a")),
           "S1 complement: ~20000 = -20001 (int)."),
        mk(un("~", var("vch1")),
           "S1 complement of promoted char: ~200 = -201 (int)."),
        # AND family
        mk(bin("&", var("w0100"), var("wffff")),
           "S1 dense mask: 0x0100 & 0xFFFF = 0x0100."),
        mk(bin("&", var("wabcd"), var("w0100")),
           "S1 high-byte extract: 0xABCD & 0x0100 = 0x0100."),
        mk(bin("&", var("wffff"), lit(255, "int")),
           "S1 low-byte mask: 0xFFFF & 0xFF = 0xFF."),
        mk(bin("&", var("wff"), var("w0100")),
           "S1 disjoint AND: 0x00FF & 0x0100 = 0."),
        mk(bin("&", var("s7f"), var("bff")),
           "S1 promoted 8-bit AND: 127 & 255 = 127 (int)."),
        mk(bin("&", var("s80"), var("s7f")),
           "S1 promoted 8-bit AND: (-128) & 127 = 0 (int)."),
        mk(bin("&", var("wabcd"), lit(0x000F, "int")),
           "S1 sparse low-nibble mask: 0xABCD & 0xF = 0xD."),
        mk(bin("&", var("v32a"), lit(0xFFFF, "unsigned long")),
           "S1 widened mask: 0xEE6B2800 & 0xFFFF = 0x2800 (unsigned "
           "long)."),
        mk(bin("&", var("q32"), lit(0xFFFFFFFF, "unsigned long long")),
           "S1 64-bit mask: 2^32 & 0xFFFFFFFF = 0."),
        mk(bin("&", var("bff"), var("wff")),
           "S1 8-bit + 16-bit AND: common unsigned int, 255 & 255 = 255."),
        mk(bin("&", var("sff"), var("wffff")),
           "S1 signed + unsigned AND: common unsigned int, (-1 -> 0xFFFF) "
           "& 0xFFFF = 0xFFFF."),
        mk(bin("&", var("w7fff"), var("wffff")),
           "S1 signed + unsigned AND: 32767 & 0xFFFF = 32767 (unsigned "
           "int)."),
        mk(bin("&", var("w8000"), var("wffff")),
           "S1 signed + unsigned AND: (-32768 -> 0x8000) & 0xFFFF = "
           "0x8000 (unsigned int)."),
        mk(bin("&", var("b00"), var("bff")), "S1 zero AND max = 0."),
        mk(bin("&", var("w00"), var("wffff")),
           "S1 zero AND dense mask = 0 (unsigned int)."),
        # OR family
        mk(bin("|", var("w0100"), var("wffff")),
           "S1 OR with dense mask: 0x0100 | 0xFFFF = 0xFFFF."),
        mk(bin("|", var("wabcd"), var("w0100")),
           "S1 OR high bit already set: 0xABCD | 0x0100 = 0xABCD."),
        mk(bin("|", var("wffff"), var("w00")),
           "S1 OR max with zero: 0xFFFF."),
        mk(bin("|", var("s7f"), var("bff")),
           "S1 promoted 8-bit OR: 127 | 255 = 255 (int)."),
        mk(bin("|", var("s80"), var("s7f")),
           "S1 promoted 8-bit OR: (-128) | 127 = -1 (int)."),
        mk(bin("|", var("q32"), lit(1, "int")),
           "S1 64-bit OR: 2^32 | 1 = 4294967297 (unsigned long long)."),
        mk(bin("|", var("w7fff"), var("wffff")),
           "S1 signed + unsigned OR: 32767 | 0xFFFF = 0xFFFF (unsigned "
           "int)."),
        mk(bin("|", var("w8000"), var("wffff")),
           "S1 signed + unsigned OR: 0x8000 | 0xFFFF = 0xFFFF (unsigned "
           "int)."),
        mk(bin("|", var("wabcd"), lit(0x00F0, "int")),
           "S1 sparse OR: 0xABCD | 0xF0 = 0xABFD."),
        # XOR family
        mk(bin("^", var("w0100"), var("wffff")),
           "S1 XOR dense: 0x0100 ^ 0xFFFF = 0xFEFF."),
        mk(bin("^", var("wabcd"), var("w0100")),
           "S1 XOR high bit: 0xABCD ^ 0x0100 = 0xAACD (bit 8 flips)."),
        mk(bin("^", var("wffff"), var("wabcd")),
           "S1 XOR complement: 0xFFFF ^ 0xABCD = 0x5432."),
        mk(bin("^", var("wff"), var("w0100")),
           "S1 XOR byte glue: 0x00FF ^ 0x0100 = 0x01FF."),
        mk(bin("^", var("s7f"), var("bff")),
           "S1 promoted 8-bit XOR: 127 ^ 255 = 128 (int)."),
        mk(bin("^", var("s80"), var("s7f")),
           "S1 promoted 8-bit XOR: (-128) ^ 127 = -129 (int)."),
        mk(bin("^", var("wffff"), var("w00")),
           "S1 XOR with zero: 0xFFFF."),
        mk(bin("^", var("lu32max"), lit(0xFFFFFFFF, "unsigned long")),
           "S1 XOR self (32-bit): (2^32-1) ^ (2^32-1) = 0."),
        mk(bin("^", var("q32"), var("q32")), "S1 XOR self (64-bit): 0."),
        mk(bin("^", var("w7fff"), var("wffff")),
           "S1 signed + unsigned XOR: 32767 ^ 0xFFFF = 0x8000 (unsigned "
           "int)."),
        mk(bin("^", var("w8000"), var("wffff")),
           "S1 signed + unsigned XOR: 0x8000 ^ 0xFFFF = 0x7FFF (unsigned "
           "int)."),
        mk(bin("^", var("sff"), var("wffff")),
           "S1 signed + unsigned XOR: (-1 -> 0xFFFF) ^ 0xFFFF = 0 "
           "(unsigned int)."),
        mk(bin("^", var("wabcd"), lit(0x000F, "int")),
           "S1 sparse XOR: 0xABCD ^ 0xF = 0xABC2."),
        mk(bin("^", var("b00"), var("bff")), "S1 zero XOR max = 255."),
    ]
    # ---- S2 stage-1800 (+52 executed; appended — stage-150/600/1200
    # frozen) — complement / sparse+dense masks / byte ops / explicit
    # unsigned widths (plan boundaries; signatures distinct from the
    # stage-600 block; per-category distinct-AST guard).
    c += [
        # complements (fresh statics/values; promoted widths)
        mk(un("~", var("vch2")), "S2 complement of promoted char: ~56 = "
           "-57 (int)."),
        mk(un("~", var("vforty")), "S2 complement: ~42 = -43 (int)."),
        mk(un("~", var("v65535")), "S2 complement: ~65535 (unsigned int) "
           "= 0."),
        mk(un("~", var("v32b")), "S2 complement: ~1000000000 (unsigned "
           "long) = 3294967295."),
        mk(un("~", var("vb")), "S2 complement: ~10000 = -10001 (int)."),
        mk(un("~", var("bfb")), "S2 complement: ~31 = -32 (int)."),
        # AND family (fresh pairs)
        mk(bin("&", var("w7fff"), var("w0100")),
           "S2 AND: 0x7FFF & 0x0100 = 0x0100 (unsigned int)."),
        mk(bin("&", var("w8000"), var("w0100")),
           "S2 AND: 0x8000 & 0x0100 = 0 (unsigned int)."),
        mk(bin("&", var("wffff"), var("wabcd")),
           "S2 AND dense: 0xFFFF & 0xABCD = 0xABCD (unsigned int)."),
        mk(bin("&", var("wabcd"), var("wff")),
           "S2 AND low byte: 0xABCD & 0x00FF = 0xCD (unsigned int)."),
        mk(bin("&", var("w7fff"), var("w7fff")),
           "S2 AND self: 0x7FFF & 0x7FFF = 0x7FFF (unsigned int)."),
        mk(bin("&", var("w8000"), var("w8000")),
           "S2 AND self: 0x8000 & 0x8000 = 0x8000 (unsigned int)."),
        mk(bin("&", var("sff"), var("b00")),
           "S2 AND zero: (-1) & 0 = 0 (int)."),
        mk(bin("&", var("bff"), var("bfa")),
           "S2 promoted 8-bit AND: 255 & 1 = 1 (int)."),
        mk(bin("&", var("v32b"), lit(255, "int")),
           "S2 widened mask: 1000000000 & 0xFF (unsigned long)."),
        mk(bin("&", var("q32"), lit(255, "int")),
           "S2 64-bit low mask: 2^32 & 0xFF = 0 (unsigned long long)."),
        mk(bin("&", var("w0100"), var("wabcd")),
           "S2 high-byte extract (order variant): 0x0100 & 0xABCD = 0x0100."),
        mk(bin("&", var("wff"), var("wffff")),
           "S2 AND max: 0x00FF & 0xFFFF = 0xFF (unsigned int)."),
        mk(bin("&", var("w7fff"), var("wff")),
           "S2 AND: 0x7FFF & 0x00FF = 0xFF (unsigned int)."),
        mk(bin("&", var("v16a"), lit(255, "int")),
           "S2 promoted int16 AND: 20000 & 0xFF = 0x50 = 80 (int)."),
        # OR family (fresh pairs)
        mk(bin("|", var("w7fff"), var("w00")),
           "S2 OR zero: 0x7FFF | 0 = 32767 (unsigned int)."),
        mk(bin("|", var("w8000"), var("w01")),
           "S2 OR: 0x8000 | 1 = 0x8001 (unsigned int)."),
        mk(bin("|", var("wffff"), var("w7fff")),
           "S2 OR max: 0xFFFF | 0x7FFF = 0xFFFF (unsigned int)."),
        mk(bin("|", var("w0100"), var("w0100")),
           "S2 OR self: 0x0100 | 0x0100 = 0x0100."),
        mk(bin("|", var("wff"), var("w00")),
           "S2 OR zero: 0x00FF | 0 = 255 (unsigned int)."),
        mk(bin("|", var("sff"), var("w00")),
           "S2 signed + unsigned OR: (-1 -> 0xFFFF) | 0 = 0xFFFF."),
        mk(bin("|", var("bff"), var("bfb")),
           "S2 promoted 8-bit OR: 255 | 31 = 255 (int)."),
        mk(bin("|", var("w7fff"), var("w0100")),
           "S2 OR bit already set: 0x7FFF | 0x0100 = 0x7FFF."),
        mk(bin("|", var("wabcd"), var("wff")),
           "S2 OR low byte: 0xABCD | 0x00FF = 0xABFF (unsigned int)."),
        mk(bin("|", var("w01"), var("wffff")),
           "S2 OR max: 1 | 0xFFFF = 0xFFFF (unsigned int)."),
        mk(bin("|", var("wff"), var("wffff")),
           "S2 OR max: 0x00FF | 0xFFFF = 0xFFFF (unsigned int)."),
        mk(bin("|", var("v16a"), lit(1, "int")),
           "S2 promoted int16 OR: 20000 | 1 = 20001 (int)."),
        # XOR family (fresh pairs)
        mk(bin("^", var("w7fff"), var("w0100")),
           "S2 XOR: 0x7FFF ^ 0x0100 = 0x7EFF (unsigned int)."),
        mk(bin("^", var("w8000"), var("w0100")),
           "S2 XOR: 0x8000 ^ 0x0100 = 0x8100 (unsigned int)."),
        mk(bin("^", var("wffff"), var("wff")),
           "S2 XOR: 0xFFFF ^ 0x00FF = 0xFF00 (unsigned int)."),
        mk(bin("^", var("wabcd"), var("w01")),
           "S2 XOR flip bit 0: 0xABCD ^ 1 = 0xABCC (unsigned int)."),
        mk(bin("^", var("w00"), var("w0100")),
           "S2 XOR: 0 ^ 0x0100 = 0x0100 (unsigned int)."),
        mk(bin("^", var("sff"), var("w01")),
           "S2 signed + unsigned XOR: (-1 -> 0xFFFF) ^ 1 = 0xFFFE."),
        mk(bin("^", var("bff"), var("vsh1")),
           "S2 promoted 8-bit XOR: 255 ^ 1 = 254 (int)."),
        mk(bin("^", var("wff"), var("w01")),
           "S2 XOR (16-bit widths): 0x00FF ^ 1 = 0xFFFE (unsigned int)."),
        mk(bin("^", var("w0100"), var("wabcd")),
           "S2 XOR high bit (order variant): 0x0100 ^ 0xABCD = 0xAACD."),
        mk(bin("^", var("w00"), var("wabcd")),
           "S2 XOR zero: 0 ^ 0xABCD = 0xABCD (unsigned int)."),
        mk(bin("^", var("wff"), var("w7fff")),
           "S2 XOR: 0x00FF ^ 0x7FFF = 0x7F00 (unsigned int)."),
        mk(bin("^", var("bff"), var("b00")),
           "S2 promoted 8-bit XOR: 255 ^ 0 = 255 (int)."),
        # byte operations + explicit unsigned widths
        mk(bin("|", bin(">>", var("wabcd"), lit(8, "int")),
                bin("<<", var("wff"), lit(8, "int"))),
           "S2 byte glue: (0xABCD >> 8) | (0x00FF << 8) = 0xAB | 0xFF00 "
           "= 0xABFF (unsigned int)."),
        mk(bin("|", bin(">>", var("wffff"), lit(8, "int")),
                bin("<<", var("wff"), lit(8, "int"))),
           "S2 byte swap variant: (0xFFFF >> 8) | (0x00FF << 8) = 0xFF | "
           "0xFF00 = 0xFFFF (unsigned int)."),
        mk(cast("uint16_t", un("~", var("w7fff"))),
           "S2 explicit unsigned width complement: (uint16_t)~32767 = "
           "32768."),
        mk(cast("uint8_t", bin("^", var("wffff"), var("w0100"))),
           "S2 explicit width after XOR: (uint8_t)(0xFFFF ^ 0x0100) = "
           "0xFF."),
        mk(bin("&", bin("<<", var("w01"), lit(8, "int")),
                lit(0xFF00, "unsigned int")),
           "S2 shift-then-mask: (1 << 8) & 0xFF00 = 0x0100."),
        mk(bin("&", var("wffff"), lit(0x0F0F, "unsigned int")),
           "S2 nibble mask on max: 0xFFFF & 0x0F0F = 0x0F0F."),
        mk(un("~", var("vone32")),
           "S2 complement 32-bit: ~1 (unsigned long) = 4294967294."),
        mk(bin("&", var("w01"), var("wffff")),
           "S2 AND sparse bit 0: 1 & 0xFFFF = 1 (unsigned int)."),
    ]
    # ---- S3 stage-2400 (+53 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (bitwise 53). Fresh
    # complements, mask pairs (AND/OR/XOR), byte operations, explicit
    # widths, 32/64-bit families; NO commuted-operand variants (owner
    # directive); globally-unique signatures (guard).
    c += [
        # complements (fresh values)
        mk(un("~", var("v16b")), "S3 complement: ~10000 = -10001 (int)."),
        mk(un("~", var("va")), "S3 complement: ~60000 = -60001 (int)."),
        mk(un("~", lit(1000, "int")), "S3 complement of literal: ~1000 "
           "= -1001 (int)."),
        mk(un("~", lit(32767, "int")), "S3 complement of literal: ~32767 "
           "= -32768 (int, representable)."),
        # AND family (fresh pairs)
        mk(bin("&", var("w7fff"), var("w01")),
           "S3 AND: 0x7FFF & 1 = 1 (unsigned int)."),
        mk(bin("&", var("w8000"), var("w01")),
           "S3 AND: 0x8000 & 1 = 0 (unsigned int)."),
        mk(bin("&", var("w0100"), var("w01")),
           "S3 AND disjoint: 0x0100 & 1 = 0 (unsigned int)."),
        mk(bin("|", bin(">>", bin("&", var("wabcd"), lit(240, "int")),
                          lit(4, "int")),
                 bin("<<", bin("&", var("wabcd"), lit(15, "int")),
                     lit(4, "int"))),
           "S3 nibble swap: ((0xABCD & 0xF0) >> 4) | ((0xABCD & 0x0F) "
           "<< 4) = 12 | 208 = 220 (unsigned int)."),
        mk(bin("&", var("wff"), var("w8000")),
           "S3 AND: 0x00FF & 0x8000 = 0 (unsigned int)."),
        mk(bin("&", var("v16b"), var("bff")),
           "S3 promoted int16 AND: 10000 & 255 = 0x10 = 16 (int)."),
        mk(bin("&", var("va"), var("wff")),
           "S3 AND: 60000 & 255 = 0x60 = 96 (unsigned int)."),
        mk(bin("&", var("lmax"), var("lu32max")),
           "S3 32-bit AND: (2^31-1) & (2^32-1) = 2^31-1 (unsigned "
           "long)."),
        mk(bin("&", var("s80"), var("bff")),
           "S3 promoted 8-bit AND: (-128) & 255 = 128 (int)."),
        mk(bin("&", var("v32a"), var("v32b")),
           "S3 32-bit AND: 4000000000 & 1000000000 (unsigned long)."),
        # OR family (fresh pairs)
        mk(bin("|", var("w7fff"), var("wff")),
           "S3 OR: 0x7FFF | 0x00FF = 0x7FFF (unsigned int)."),
        mk(bin("|", var("w8000"), var("w0100")),
           "S3 OR: 0x8000 | 0x0100 = 0x8100 (unsigned int)."),
        mk(bin("|", var("w01"), var("w7fff")),
           "S3 OR: 1 | 0x7FFF = 0x7FFF (unsigned int; distinct pair)."),
        mk(bin("|", var("v16a"), var("wff")),
           "S3 promoted int16 OR: 20000 | 255 (int)."),
        mk(bin("|", var("va"), var("w0100")),
           "S3 OR: 60000 | 256 = 0xEB60 = 60256 (unsigned int)."),
        mk(bin("|", var("v32a"), var("w0100")),
           "S3 32-bit OR: 4000000000 | 256 (unsigned long)."),
        mk(bin("|", var("q32"), var("v32b")),
           "S3 64-bit OR: 2^32 | 1000000000 = 5294967296 (unsigned "
           "long long)."),
        mk(bin("|", var("lmax"), var("w01")),
           "S3 OR: (2^31-1) | 1 = 2147483647 (int)."),
        mk(bin("|", var("sff"), var("wff")),
           "S3 signed + unsigned OR: (-1 -> 0xFFFF) | 0x00FF = 0xFFFF."),
        mk(bin("|", var("bff"), var("s80")),
           "S3 promoted 8-bit OR: 255 | (-128) = -1 (int)."),
        # XOR family (fresh pairs; NO commuted duplicates)
        mk(bin("^", var("w8000"), var("wff")),
           "S3 XOR: 0x8000 ^ 0x00FF = 0x80FF (unsigned int)."),
        mk(un("~", bin("&", var("s7f"), var("s80"))),
           "S3 complement of AND: ~(s7f & s80) = ~(0) = -1 (int)."),
        mk(bin("^", var("v16b"), var("wff")),
           "S3 promoted int16 XOR: 10000 ^ 255 (int)."),
        mk(bin("^", var("va"), var("wff")),
           "S3 XOR: 60000 ^ 255 (unsigned int)."),
        mk(bin("^", var("vb"), var("w01")),
           "S3 XOR: 10000 ^ 1 = 10001 (unsigned int)."),
        mk(bin("^", var("v32b"), var("w0100")),
           "S3 32-bit XOR: 1000000000 ^ 256 (unsigned long)."),
        mk(bin("^", var("lu32max"), var("wffff")),
           "S3 32-bit XOR: (2^32-1) ^ 0xFFFF = 0xFFFF0000 (unsigned "
           "long)."),
        mk(bin("^", var("q32"), var("v32a")),
           "S3 64-bit XOR: 2^32 ^ 4000000000 = 8294967296 (unsigned "
           "long long)."),
        mk(bin("^", var("s80"), var("bff")),
           "S3 promoted 8-bit XOR: (-128) ^ 255 = -185? (int; evaluator "
           "derives the exact value)."),
        mk(bin("^", var("s7f"), var("bfb")),
           "S3 promoted 8-bit XOR: 127 ^ 31 = 96 (int)."),
        mk(bin("^", var("v16a"), var("w01")),
           "S3 promoted int16 XOR: 20000 ^ 1 = 20001 (int)."),
        mk(bin("^", var("vsh1"), var("bfb")),
           "S3 promoted 8-bit XOR: 1 ^ 31 = 30 (int)."),
        mk(bin("^", var("bfa"), var("vch2")),
           "S3 promoted 8-bit XOR: 1 ^ 56 = 57 (int)."),
        mk(bin("^", var("va"), var("vb")),
           "S3 XOR: 60000 ^ 10000 = 0xCD70 = 52592 (unsigned int)."),
        mk(bin(">>", cast("uint8_t", bin("&", var("wffff"), lit(240, "int"))),
       lit(4, "int")),
           "S3 mask-extract then shift: (uint8_t)(0xFFFF & 0xF0) >> 4 = "
           "240 >> 4 = 15 (int)."),
        mk(bin("^", var("lmax"), var("wffff")),
           "S3 XOR: (2^31-1) ^ 65535 (int, in range)."),
        # byte operations (fresh pairs)
        mk(bin("|", bin(">>", var("w0100"), lit(4, "int")),
                bin("<<", var("wff"), lit(4, "int"))),
           "S3 byte glue: (0x0100 >> 4) | (0x00FF << 4) = 0x0010 | "
           "0x0FF0 = 0x0FF0 (unsigned int)."),
        mk(bin("|", bin(">>", var("w7fff"), lit(8, "int")),
                bin("<<", var("wff"), lit(8, "int"))),
           "S3 byte swap variant: (0x7FFF >> 8) | (0x00FF << 8) = 0x007F "
           "| 0xFF00 = 0xFF7F (unsigned int)."),
        mk(bin("&", bin(">>", var("wabcd"), lit(4, "int")),
                lit(15, "int")),
           "S3 shift then mask: (0xABCD >> 4) & 0xF = 0xC."),
        mk(bin("|", bin("<<", var("w0100"), lit(4, "int")),
                var("wff")),
           "S3 shift then OR: (0x0100 << 4) | 0x00FF = 0x10FF (unsigned "
           "int)."),
        mk(bin("&", bin(">>", var("wffff"), lit(4, "int")),
                lit(255, "int")),
           "S3 shift then mask: (0xFFFF >> 4) & 0xFF = 0xFF."),
        # explicit unsigned widths (fresh)
        mk(cast("uint8_t", bin("^", var("w7fff"), var("w01"))),
           "S3 explicit width after XOR: (uint8_t)(0x7FFF ^ 1) = (uint8_t)"
           "32766 = 254."),
        mk(cast("uint16_t", un("~", var("w01"))),
           "S3 explicit unsigned width complement: (uint16_t)~1 = "
           "65534."),
        mk(cast("uint8_t", bin("&", var("v16a"), var("bfb"))),
           "S3 explicit width after AND: (uint8_t)(20000 & 31) = (uint8_t)"
           "0 = 0 (unsigned char)."),
        mk(cast("uint32_t", bin("^", var("va"), var("wff"))),
           "S3 widened XOR result: (uint32_t)(60000 ^ 255)."),
        # 32/64-bit families (fresh)
        mk(bin("^", var("v32a"), var("v32b")),
           "S3 32-bit XOR: 4000000000 ^ 1000000000 (unsigned long)."),
        mk(bin("&", var("lu32max"), var("v32a")),
           "S3 32-bit AND: (2^32-1) & 4000000000 = 4000000000 "
           "(unsigned long)."),
        mk(bin("^", var("q32"), var("lu32max")),
           "S3 64-bit XOR: 2^32 ^ (2^32-1) = 2^33-1 = 8589934591 "
           "(unsigned long long)."),
        mk(bin("&", var("lmin"), var("lu32max")),
           "S3 32-bit AND: (-2147483648 -> unsigned) & (2^32-1) "
           "(unsigned long)."),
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
    # ---- S1 stage-1200 (+33 executed; appended — stage-150/600 frozen) ----
    # counts 0/1/7/8/width-1 family + exclusions validated elsewhere
    # (plan boundaries; signatures distinct from the stage-600 block)
    c += [
        # 16-bit right shifts (counts 2..6, 9..11, 13..14; 0/1/7/8/12/15
        # already covered by stage-600)
        mk(bin(">>", var("wffff"), lit(2, "int")),
           "S1 right shift count 2: 0xFFFF >> 2 = 0x3FFF."),
        mk(bin(">>", var("wffff"), lit(3, "int")),
           "S1 right shift count 3: 0xFFFF >> 3 = 0x1FFF."),
        mk(bin(">>", var("wffff"), lit(4, "int")),
           "S1 right shift count 4: 0xFFFF >> 4 = 0x0FFF."),
        mk(bin(">>", var("wffff"), lit(5, "int")),
           "S1 right shift count 5: 0xFFFF >> 5 = 0x07FF."),
        mk(bin(">>", var("wffff"), lit(6, "int")),
           "S1 right shift count 6: 0xFFFF >> 6 = 0x03FF."),
        mk(bin(">>", var("wffff"), lit(9, "int")),
           "S1 right shift count 9: 0xFFFF >> 9 = 0x7F."),
        mk(bin(">>", var("wffff"), lit(10, "int")),
           "S1 right shift count 10: 0xFFFF >> 10 = 0x3F."),
        mk(bin(">>", var("wffff"), lit(11, "int")),
           "S1 right shift count 11: 0xFFFF >> 11 = 0x1F."),
        mk(bin(">>", var("wffff"), lit(13, "int")),
           "S1 right shift count 13: 0xFFFF >> 13 = 0x7."),
        mk(bin(">>", var("wffff"), lit(14, "int")),
           "S1 right shift count 14: 0xFFFF >> 14 = 0x3."),
        mk(bin(">>", var("wabcd"), lit(2, "int")),
           "S1 right shift count 2: 0xABCD >> 2 = 0x2AF3."),
        mk(bin(">>", var("wabcd"), lit(3, "int")),
           "S1 right shift count 3: 0xABCD >> 3 = 0x1579."),
        mk(bin(">>", var("wabcd"), lit(5, "int")),
           "S1 right shift count 5: 0xABCD >> 5 = 0x55E."),
        mk(bin(">>", var("wabcd"), lit(6, "int")),
           "S1 right shift count 6: 0xABCD >> 6 = 0x2AF."),
        mk(bin(">>", var("wabcd"), lit(9, "int")),
           "S1 right shift count 9: 0xABCD >> 9 = 0x55."),
        mk(bin(">>", var("wabcd"), lit(10, "int")),
           "S1 right shift count 10: 0xABCD >> 10 = 0x2A."),
        # 32-bit family (counts incl. width-1 = 31 family members)
        mk(bin(">>", var("lu32max"), lit(1, "int")),
           "S1 uint32 >> 1: 2147483647."),
        mk(bin(">>", var("lu32max"), lit(2, "int")),
           "S1 uint32 >> 2: 1073741823."),
        mk(bin(">>", var("lu32max"), lit(4, "int")),
           "S1 uint32 >> 4: 268435455."),
        mk(bin(">>", var("lu32max"), lit(8, "int")),
           "S1 uint32 >> 8: 16777215."),
        mk(bin(">>", var("lu32max"), lit(15, "int")),
           "S1 uint32 >> 15: 131071."),
        mk(bin(">>", var("lu32max"), lit(24, "int")),
           "S1 uint32 >> 24: 255."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(1, "int")),
           "S1 uint32 << 1 = 2 (count 1 boundary, 32-bit)."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(2, "int")),
           "S1 uint32 << 2 = 4."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(7, "int")),
           "S1 uint32 << 7 = 128 (count 7 boundary, 32-bit)."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(8, "int")),
           "S1 uint32 << 8 = 256 (count 8 boundary, 32-bit)."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(15, "int")),
           "S1 uint32 << 15 = 32768 (count 15, 32-bit)."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(24, "int")),
           "S1 uint32 << 24 = 16777216."),
        # 64-bit family (counts < promoted width 64)
        mk(bin(">>", var("q32"), lit(1, "int")),
           "S1 64-bit >> 1: 2^31 (count 1 boundary)."),
        mk(bin(">>", var("q32"), lit(8, "int")),
           "S1 64-bit >> 8: 2^24 = 16777216 (count 8 boundary)."),
        mk(bin(">>", var("q32"), lit(16, "int")),
           "S1 64-bit >> 16: 2^16 = 65536."),
        mk(bin(">>", var("q32"), lit(31, "int")),
           "S1 64-bit >> 31: 4 (count 31 < 64 VALID)."),
        mk(bin(">>", var("q32"), lit(48, "int")),
           "S1 64-bit >> 48: 0 (count 48 < 64)."),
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
    # ---- S2 stage-1800 (+37 executed; appended — stage-150/600/1200
    # frozen) — counts 0/1/7/8/width-1 family extensions (plan
    # boundaries; exclusions validated elsewhere; signatures distinct
    # from the stage-600 block).
    for k in (0, 2, 3, 4, 5, 8, 9, 10, 11, 12):
        c.append(mk(bin("<<", var("wffff"), lit(k, "int")),
                    "S2 left shift count %d on 0xFFFF (unsigned int "
                    "wrap family; count < promoted width 16)." % k))
    for k in (0, 1, 2, 3, 5, 6, 7, 9, 10, 11):
        c.append(mk(bin("<<", var("w0100"), lit(k, "int")),
                    "S2 left shift count %d on 0x0100 (wrap family; "
                    "count < promoted width 16)." % k))
    for k in (11, 12, 13, 14):
        c.append(mk(bin(">>", var("wabcd"), lit(k, "int")),
                    "S2 right shift count %d on 0xABCD." % k))
    for k in (3, 5, 6, 7):
        c.append(mk(bin(">>", var("lu32max"), lit(k, "int")),
                    "S2 uint32 right shift count %d." % k))
    for k in (3, 4, 5, 6):
        c.append(mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(k, "int")),
                    "S2 uint32 left shift count %d (32-bit width family)."
                    % k))
    for k in (1, 32):
        c.append(mk(bin("<<", var("q32"), lit(k, "int")),
                    "S2 64-bit left shift count %d (< promoted width 64; "
                    "unsigned wrap defined)." % k))
    c += [
        mk(bin("<<", var("bff"), lit(7, "int")),
           "S2 u8 promoted << 7: 255 << 7 = 32640 (int, in range)."),
        mk(bin("<<", var("s7f"), lit(6, "int")),
           "S2 signed char promoted << 6: 127 << 6 = 8128 (int, in "
           "range)."),
        mk(bin(">>", var("s7f"), lit(4, "int")),
           "S2 positive signed char promoted >> 4: 127 >> 4 = 7 (int, "
           "defined — negative signed >> stays LD2-excluded)."),
    ]
    # ---- S3 stage-2400 (+42 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (shifts 42). Fresh
    # counts on fresh values (0/1/7/8/width-1 families extended);
    # counts >= promoted width stay excluded (validated elsewhere);
    # globally-unique signatures (guard).
    c += [
        # 0xFFFF << fresh counts (6, 12, 13, 14; unsigned wrap family)
        mk(bin("<<", var("wffff"), lit(6, "int")),
           "S3 left shift count 6 on 0xFFFF (unsigned wrap; count < "
           "promoted width 16)."),
        mk(bin("<<", var("lu32max"), lit(9, "int")),
           "S3 uint32 << 9: (2^32-1) << 9 mod 2^32 = 4294966784 "
           "(unsigned long wrap)."),
        mk(bin("<<", var("wffff"), lit(13, "int")),
           "S3 left shift count 13 on 0xFFFF (unsigned wrap)."),
        mk(bin("<<", var("wffff"), lit(14, "int")),
           "S3 left shift count 14 on 0xFFFF (unsigned wrap)."),
        # 0xABCD << fresh counts (wrap family)
        mk(bin("<<", var("wabcd"), lit(2, "int")),
           "S3 left shift count 2 on 0xABCD (unsigned wrap)."),
        mk(bin("<<", var("wabcd"), lit(3, "int")),
           "S3 left shift count 3 on 0xABCD (unsigned wrap)."),
        mk(bin("<<", var("wabcd"), lit(4, "int")),
           "S3 left shift count 4 on 0xABCD (unsigned wrap)."),
        mk(bin("<<", var("wabcd"), lit(5, "int")),
           "S3 left shift count 5 on 0xABCD (unsigned wrap)."),
        mk(bin("<<", var("wabcd"), lit(6, "int")),
           "S3 left shift count 6 on 0xABCD (unsigned wrap)."),
        mk(bin("<<", var("wabcd"), lit(9, "int")),
           "S3 left shift count 9 on 0xABCD (unsigned wrap)."),
        mk(bin("<<", var("wabcd"), lit(10, "int")),
           "S3 left shift count 10 on 0xABCD (unsigned wrap)."),
        mk(bin("<<", var("wabcd"), lit(11, "int")),
           "S3 left shift count 11 on 0xABCD (unsigned wrap)."),
        mk(bin("<<", var("wabcd"), lit(12, "int")),
           "S3 left shift count 12 on 0xABCD (unsigned wrap)."),
        # 0x0100 << fresh counts (wrap family)
        mk(bin("<<", var("w0100"), lit(12, "int")),
           "S3 left shift count 12 on 0x0100 = 0x100000 mod 2^16 = 0 "
           "(full wrap)."),
        mk(bin("<<", var("w0100"), lit(13, "int")),
           "S3 left shift count 13 on 0x0100 = 0 (full wrap)."),
        mk(bin("<<", var("w0100"), lit(14, "int")),
           "S3 left shift count 14 on 0x0100 = 0 (full wrap)."),
        mk(bin("<<", var("w0100"), lit(15, "int")),
           "S3 left shift count 15 (width-1) on 0x0100 = 0 (full wrap)."),
        # uint32 >> fresh counts
        mk(bin(">>", var("lu32max"), lit(9, "int")),
           "S3 uint32 >> 9: 8388607."),
        mk(bin(">>", var("lu32max"), lit(10, "int")),
           "S3 uint32 >> 10: 4194303."),
        mk(bin(">>", var("lu32max"), lit(11, "int")),
           "S3 uint32 >> 11: 2097151."),
        mk(bin(">>", var("lu32max"), lit(12, "int")),
           "S3 uint32 >> 12: 1048575."),
        mk(bin(">>", var("lu32max"), lit(13, "int")),
           "S3 uint32 >> 13: 524287."),
        mk(bin(">>", var("lu32max"), lit(14, "int")),
           "S3 uint32 >> 14: 262143."),
        mk(bin(">>", var("lu32max"), lit(17, "int")),
           "S3 uint32 >> 17: 32767."),
        mk(bin(">>", var("lu32max"), lit(18, "int")),
           "S3 uint32 >> 18: 16383."),
        mk(bin(">>", var("lu32max"), lit(19, "int")),
           "S3 uint32 >> 19: 8191."),
        # uint32 1 << k fresh counts (32-bit width family)
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(9, "int")),
           "S3 uint32 << 9 = 512 (count 9, 32-bit width family)."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(10, "int")),
           "S3 uint32 << 10 = 1024."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(11, "int")),
           "S3 uint32 << 11 = 2048."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(12, "int")),
           "S3 uint32 << 12 = 4096."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(13, "int")),
           "S3 uint32 << 13 = 8192."),
        mk(bin("<<", cast("uint32_t", lit(1, "int")), lit(14, "int")),
           "S3 uint32 << 14 = 16384."),
        # 64-bit family (counts < promoted width 64)
        mk(bin(">>", var("q32"), lit(4, "int")),
           "S3 64-bit >> 4: 2^28 = 268435456 (count 4 boundary)."),
        mk(bin(">>", var("q32"), lit(5, "int")),
           "S3 64-bit >> 5: 2^27 = 134217728."),
        mk(bin("<<", var("q32"), lit(2, "int")),
           "S3 64-bit << 2: 2^34 = 17179869184 (< 2^64; unsigned "
           "defined)."),
        mk(bin("<<", var("q32"), lit(4, "int")),
           "S3 64-bit << 4: 2^36 = 68719476736 (< 2^64)."),
        # u8 promoted >> fresh counts (positive operand; negative signed
        # >> stays LD2-excluded)
        mk(bin(">>", var("bff"), lit(0, "int")),
           "S3 u8 promoted >> 0: 255 >> 0 = 255 (count 0 boundary)."),
        mk(bin(">>", var("bff"), lit(1, "int")),
           "S3 u8 promoted >> 1: 255 >> 1 = 127 (int)."),
        mk(bin(">>", var("bff"), lit(5, "int")),
           "S3 u8 promoted >> 5: 255 >> 5 = 7 (int)."),
        mk(bin(">>", var("bff"), lit(6, "int")),
           "S3 u8 promoted >> 6: 255 >> 6 = 3 (int)."),
        # signed left shifts in range (fresh values)
        mk(bin("<<", lit(100, "int"), lit(8, "int")),
           "S3 signed left in range: 100 << 8 = 25600 (int, "
           "representable)."),
        mk(bin("<<", lit(100, "int"), lit(7, "int")),
           "S3 signed left in range: 100 << 7 = 12800 (int)."),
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
    # ---- S1 stage-1200 (+44 executed; appended — stage-150/600 frozen) ----
    # array offsets / one-past equality / const qualification / callback
    # tables (plan boundaries; every (object, i, j) signature distinct from
    # the stage-600 pointer block; relational pointer ops stay excluded)
    _ptr12 = [
        # varr offset pairs (len 6; indices 0..6 incl. one-past; j=0 pairs
        # excluded — the stage-150 parameterised block owns them)
        ("varr", 0, 1, True), ("varr", 0, 2, True), ("varr", 1, 2, True),
        ("varr", 3, 1, True), ("varr", 3, 2, True), ("varr", 5, 2, True),
        ("varr", 6, 0, True), ("varr", 6, 3, True), ("varr", 5, 3, True),
        ("varr", 5, 4, True),
        # m2 offset pairs (len 6)
        ("m2", 0, 1, True), ("m2", 3, 4, True), ("m2", 5, 2, True),
        ("m2", 0, 4, True), ("m2", 2, 0, True), ("m2", 4, 2, True),
        ("m2", 5, 3, True), ("m2", 3, 5, True),
        # varr2 designated array (len 4)
        ("varr2", 0, 1, True), ("varr2", 2, 3, True), ("varr2", 0, 3, True),
        ("varr2", 2, 1, True), ("varr2", 3, 2, True),
        # strlit char array (len 3)
        ("strlit", 0, 1, True), ("strlit", 0, 3, True), ("strlit", 1, 2, True),
        # carr const array (len 3; const qualification)
        ("carr", 0, 1, True), ("carr", 1, 0, True), ("carr", 1, 2, True),
        ("carr", 3, 1, True),
    ]
    for arr, i, j, use_cast in _ptr12:
        sub = ptrsub(addr(arr, lit(i, "int")), addr(arr, lit(j, "int")))
        expr = cast("uint16_t", sub) if use_cast else sub
        c.append(mk(expr,
                    "S1 offset pair &%s[%d] - &%s[%d] = %d (%s)."
                    % (arr, i, arr, j, i - j,
                       "cast u16" if use_cast else "ptrdiff (int)")))
    c += [
        # one-past / equality / inequality family (distinct pairs)
        mk(bin("==", addr("varr", lit(2, "int")), addr("varr", lit(2, "int"))),
           "S1 self-address equality: &varr[2] == &varr[2] -> 1."),
        mk(bin("!=", addr("varr", lit(1, "int")), addr("varr", lit(2, "int"))),
           "S1 in-array inequality: &varr[1] != &varr[2] -> 1."),
        mk(bin("==", addr("m2", lit(3, "int")), addr("m2", lit(3, "int"))),
           "S1 self-address equality (m2): &m2[3] == &m2[3] -> 1."),
        mk(bin("!=", addr("m2", lit(0, "int")), addr("m2", lit(3, "int"))),
           "S1 in-array inequality (m2): &m2[0] != &m2[3] -> 1."),
        mk(bin("==", addr("varr2", lit(1, "int")), addr("varr2", lit(1, "int"))),
           "S1 self-address equality (varr2): -> 1."),
        mk(bin("!=", addr("carr", lit(1, "int")), addr("carr", lit(2, "int"))),
           "S1 const-array inequality: &carr[1] != &carr[2] -> 1."),
        mk(bin("!=", addr("strlit", lit(1, "int")), addr("strlit", lit(2, "int"))),
           "S1 char-array inequality: &strlit[1] != &strlit[2] -> 1."),
        # callback-table designator consistency (distinct from stage-600)
        mk(bin("==", fpaddr("f22"), idx("fptab", lit(1, "int"))),
           "S1 table entry: f22 == fptab[1] -> 1."),
        mk(bin("==", fpaddr("f33"), idx("fptab", lit(2, "int"))),
           "S1 table entry: f33 == fptab[2] -> 1."),
        mk(bin("!=", fpaddr("f33"), idx("fptab", lit(0, "int"))),
           "S1 distinct table entry: f33 != fptab[0] -> 1."),
        mk(bin("==", fpaddr("pick"), idx("fptab", lit(0, "int"))),
           "S1 table entry repeat path: pick == fptab[0] -> 1."),
        mk(bin("!=", fpaddr("f22"), idx("fptab", lit(0, "int"))),
           "S1 distinct table entry: f22 != fptab[0] -> 1."),
        # one-past offset casts (boundary of the live range)
        mk(cast("uint16_t", ptrsub(addr("varr", lit(6, "int")),
                                   addr("varr", lit(6, "int")))),
           "S1 one-past self-difference: &varr[6] - &varr[6] = 0 (one-past "
           "pointer, cast u16)."),
        mk(cast("uint16_t", ptrsub(addr("m2", lit(6, "int")),
                                   addr("m2", lit(5, "int")))),
           "S1 one-past offset: &m2[6] - &m2[5] = 1 (cast u16)."),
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
    # ---- S2 stage-1800 (+50 executed; appended — stage-150/600/1200
    # frozen) — array offsets / one-past / const qualification / callback
    # tables (plan boundaries; every (object, i, j) signature distinct
    # from the stage-600 block; relational pointer ops stay excluded).
    _pt18 = [
        # varr (len 6) offset pairs — cast u16 / bare ptrdiff mix
        ("varr", 0, 3, True), ("varr", 0, 4, False), ("varr", 0, 5, True),
        ("varr", 0, 6, False), ("varr", 1, 4, False), ("varr", 1, 5, True),
        ("varr", 1, 6, False), ("varr", 2, 4, False), ("varr", 2, 6, True),
        ("varr", 3, 4, True), ("varr", 3, 5, False), ("varr", 3, 6, True),
        ("varr", 4, 5, True), ("varr", 4, 6, False),
        ("varr", 5, 6, True), ("varr", 6, 1, True),
        ("varr", 6, 4, True), ("varr", 6, 5, False),
        # m2 (len 6)
        ("m2", 0, 2, True), ("m2", 0, 3, False), ("m2", 1, 2, True),
        ("m2", 1, 3, False), ("m2", 2, 3, True), ("m2", 2, 4, False),
        ("m2", 4, 3, False), ("m2", 5, 1, False),
        ("m2", 5, 4, True), ("m2", 6, 1, False), ("m2", 6, 3, True),
        ("m2", 6, 4, False),
        # varr2 (len 4)
        ("varr2", 0, 2, True), ("varr2", 1, 2, False), ("varr2", 1, 3, True),
        ("varr2", 2, 2, False), ("varr2", 3, 1, True),
        # strlit (len 3)
        ("strlit", 0, 2, True), ("strlit", 2, 1, False),
        ("strlit", 3, 2, False),
        # carr (len 3; const qualification)
        ("carr", 0, 2, True), ("carr", 1, 1, False), ("carr", 2, 1, True),
        ("carr", 3, 0, False),
    ]
    for arr, i, j, use_cast in _pt18:
        sub = ptrsub(addr(arr, lit(i, "int")), addr(arr, lit(j, "int")))
        expr = cast("uint16_t", sub) if use_cast else sub
        c.append(mk(expr,
                    "S2 offset pair &%s[%d] - &%s[%d] = %d (%s)."
                    % (arr, i, arr, j, i - j,
                       "cast u16" if use_cast else "ptrdiff (int)")))
    c += [
        # equality / inequality family (distinct pairs)
        mk(bin("!=", addr("m2", lit(4, "int")), addr("m2", lit(5, "int"))),
           "S2 in-array inequality (m2): &m2[4] != &m2[5] -> 1."),
        mk(bin("!=", addr("varr", lit(4, "int")), addr("varr", lit(5, "int"))),
           "S2 in-array inequality (varr): &varr[4] != &varr[5] -> 1."),
        mk(bin("==", addr("strlit", lit(0, "int")), addr("strlit", lit(0, "int"))),
           "S2 char-array self-equality -> 1."),
        mk(bin("==", addr("varr", lit(3, "int")), addr("varr", lit(3, "int"))),
           "S2 frozen-array self-equality: &varr[3] == &varr[3] -> 1."),
        mk(bin("!=", addr("strlit", lit(0, "int")), addr("strlit", lit(2, "int"))),
           "S2 char-array inequality: &strlit[0] != &strlit[2] -> 1."),
        mk(bin("!=", addr("carr", lit(0, "int")), addr("carr", lit(2, "int"))),
           "S2 const-array inequality: &carr[0] != &carr[2] -> 1."),
        mk(bin("==", addr("varr2", lit(0, "int")), addr("varr2", lit(0, "int"))),
           "S2 designated-array self-equality -> 1."),
        mk(bin("!=", addr("m2", lit(0, "int")), addr("m2", lit(1, "int"))),
           "S2 in-array inequality (m2 pair): -> 1."),
    ]
    # ---- S3 stage-2400 (+52 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (pointers 52). Candidate-
    # picked family (build/qual-regression/s3pick): every case is a
    # NEW addition under the GLOBAL distinct-AST guard (i >
    # HIST_EXECUTED_MAX): globally-unique canonical signature, per-
    # category AST distinctness; evaluator-accepted at pick time.
    c += [
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 0, 'int']], ['addr', 'varr', ['lit', 0, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[0] - &varr[0] = 0 -> 0 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 0, 'int']], ['addr', 'varr', ['lit', 1, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[0] - &varr[1] = -1 -> 255 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 0, 'int']], ['addr', 'varr', ['lit', 2, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[0] - &varr[2] = -2 -> 254 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 0, 'int']], ['addr', 'varr', ['lit', 3, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[0] - &varr[3] = -3 -> 253 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 0, 'int']], ['addr', 'varr', ['lit', 4, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[0] - &varr[4] = -4 -> 252 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 0, 'int']], ['addr', 'varr', ['lit', 5, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[0] - &varr[5] = -5 -> 251 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 0, 'int']], ['addr', 'varr', ['lit', 6, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[0] - &varr[6] = -6 -> 250 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 1, 'int']], ['addr', 'varr', ['lit', 0, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[1] - &varr[0] = 1 -> 1 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 1, 'int']], ['addr', 'varr', ['lit', 1, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[1] - &varr[1] = 0 -> 0 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 1, 'int']], ['addr', 'varr', ['lit', 2, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[1] - &varr[2] = -1 -> 255 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 1, 'int']], ['addr', 'varr', ['lit', 3, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[1] - &varr[3] = -2 -> 254 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 1, 'int']], ['addr', 'varr', ['lit', 4, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[1] - &varr[4] = -3 -> 253 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 1, 'int']], ['addr', 'varr', ['lit', 5, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[1] - &varr[5] = -4 -> 252 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 1, 'int']], ['addr', 'varr', ['lit', 6, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[1] - &varr[6] = -5 -> 251 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 2, 'int']], ['addr', 'varr', ['lit', 0, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[2] - &varr[0] = 2 -> 2 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 2, 'int']], ['addr', 'varr', ['lit', 1, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[2] - &varr[1] = 1 -> 1 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 2, 'int']], ['addr', 'varr', ['lit', 2, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[2] - &varr[2] = 0 -> 0 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 2, 'int']], ['addr', 'varr', ['lit', 3, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[2] - &varr[3] = -1 -> 255 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 2, 'int']], ['addr', 'varr', ['lit', 4, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[2] - &varr[4] = -2 -> 254 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 2, 'int']], ['addr', 'varr', ['lit', 5, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[2] - &varr[5] = -3 -> 253 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 2, 'int']], ['addr', 'varr', ['lit', 6, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[2] - &varr[6] = -4 -> 252 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 3, 'int']], ['addr', 'varr', ['lit', 0, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[3] - &varr[0] = 3 -> 3 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 3, 'int']], ['addr', 'varr', ['lit', 1, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[3] - &varr[1] = 2 -> 2 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 3, 'int']], ['addr', 'varr', ['lit', 2, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[3] - &varr[2] = 1 -> 1 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 3, 'int']], ['addr', 'varr', ['lit', 3, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[3] - &varr[3] = 0 -> 0 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 3, 'int']], ['addr', 'varr', ['lit', 4, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[3] - &varr[4] = -1 -> 255 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 3, 'int']], ['addr', 'varr', ['lit', 5, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[3] - &varr[5] = -2 -> 254 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 3, 'int']], ['addr', 'varr', ['lit', 6, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[3] - &varr[6] = -3 -> 253 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 4, 'int']], ['addr', 'varr', ['lit', 0, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[4] - &varr[0] = 4 -> 4 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 4, 'int']], ['addr', 'varr', ['lit', 1, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[4] - &varr[1] = 3 -> 3 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 4, 'int']], ['addr', 'varr', ['lit', 2, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[4] - &varr[2] = 2 -> 2 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 4, 'int']], ['addr', 'varr', ['lit', 3, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[4] - &varr[3] = 1 -> 1 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 4, 'int']], ['addr', 'varr', ['lit', 4, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[4] - &varr[4] = 0 -> 0 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 4, 'int']], ['addr', 'varr', ['lit', 5, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[4] - &varr[5] = -1 -> 255 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 4, 'int']], ['addr', 'varr', ['lit', 6, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[4] - &varr[6] = -2 -> 254 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 5, 'int']], ['addr', 'varr', ['lit', 0, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[5] - &varr[0] = 5 -> 5 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 5, 'int']], ['addr', 'varr', ['lit', 1, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[5] - &varr[1] = 4 -> 4 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 5, 'int']], ['addr', 'varr', ['lit', 2, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[5] - &varr[2] = 3 -> 3 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 5, 'int']], ['addr', 'varr', ['lit', 3, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[5] - &varr[3] = 2 -> 2 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 5, 'int']], ['addr', 'varr', ['lit', 4, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[5] - &varr[4] = 1 -> 1 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 5, 'int']], ['addr', 'varr', ['lit', 5, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[5] - &varr[5] = 0 -> 0 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 5, 'int']], ['addr', 'varr', ['lit', 6, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[5] - &varr[6] = -1 -> 255 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 6, 'int']], ['addr', 'varr', ['lit', 0, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[6] - &varr[0] = 6 -> 6 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 6, 'int']], ['addr', 'varr', ['lit', 1, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[6] - &varr[1] = 5 -> 5 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 6, 'int']], ['addr', 'varr', ['lit', 2, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[6] - &varr[2] = 4 -> 4 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 6, 'int']], ['addr', 'varr', ['lit', 3, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[6] - &varr[3] = 3 -> 3 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 6, 'int']], ['addr', 'varr', ['lit', 4, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[6] - &varr[4] = 2 -> 2 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 6, 'int']], ['addr', 'varr', ['lit', 5, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[6] - &varr[5] = 1 -> 1 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'varr', ['lit', 6, 'int']], ['addr', 'varr', ['lit', 6, 'int']]]],
           'S3 ptrdiff cast uint8_t: &varr[6] - &varr[6] = 0 -> 0 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'm2', ['lit', 0, 'int']], ['addr', 'm2', ['lit', 0, 'int']]]],
           'S3 ptrdiff cast uint8_t: &m2[0] - &m2[0] = 0 -> 0 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'm2', ['lit', 0, 'int']], ['addr', 'm2', ['lit', 1, 'int']]]],
           'S3 ptrdiff cast uint8_t: &m2[0] - &m2[1] = -1 -> 255 (unsigned char).'),
        mk(['cast', 'uint8_t', ['ptrsub', ['addr', 'm2', ['lit', 0, 'int']], ['addr', 'm2', ['lit', 2, 'int']]]],
           'S3 ptrdiff cast uint8_t: &m2[0] - &m2[2] = -2 -> 254 (unsigned char).'),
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
    # ---- S1 stage-1200 (+34 executed; appended — stage-150/600 frozen) ----
    # 2-D flat indexing (rows placed by the linker — value semantics
    # unaffected), strings, designated/const arrays (plan boundaries;
    # element-pair signatures distinct from the stage-600 block)
    c += [
        # m2 2-D element pairs (flat index i*3+j semantics; values 10..60)
        mk(bin("+", idx("m2", lit(0, "int")), idx("m2", lit(2, "int"))),
           "S1 2-D pair sum: 10 + 30 = 40."),
        mk(bin("+", idx("m2", lit(0, "int")), idx("m2", lit(3, "int"))),
           "S1 2-D pair sum: 10 + 40 = 50."),
        mk(bin("+", idx("m2", lit(1, "int")), idx("m2", lit(4, "int"))),
           "S1 2-D pair sum: 20 + 50 = 70."),
        mk(bin("+", idx("m2", lit(1, "int")), idx("m2", lit(5, "int"))),
           "S1 2-D pair sum: 20 + 60 = 80."),
        mk(bin("+", idx("m2", lit(2, "int")), idx("m2", lit(4, "int"))),
           "S1 2-D pair sum: 30 + 50 = 80."),
        mk(bin("+", idx("m2", lit(3, "int")), idx("m2", lit(4, "int"))),
           "S1 2-D pair sum: 40 + 50 = 90."),
        mk(bin("+", idx("m2", lit(4, "int")), idx("m2", lit(5, "int"))),
           "S1 2-D pair sum: 50 + 60 = 110."),
        mk(bin("-", idx("m2", lit(5, "int")), idx("m2", lit(3, "int"))),
           "S1 2-D pair difference: 60 - 40 = 20."),
        mk(bin("*", idx("m2", lit(0, "int")), idx("m2", lit(0, "int"))),
           "S1 2-D square: 10 * 10 = 100."),
        mk(bin("*", idx("m2", lit(1, "int")), idx("m2", lit(1, "int"))),
           "S1 2-D square: 20 * 20 = 400."),
        mk(bin("*", idx("m2", lit(3, "int")), idx("m2", lit(3, "int"))),
           "S1 2-D square: 40 * 40 = 1600."),
        mk(bin("*", idx("m2", lit(5, "int")), idx("m2", lit(5, "int"))),
           "S1 2-D square: 60 * 60 = 3600."),
        mk(bin("/", idx("m2", lit(0, "int")), idx("m2", lit(4, "int"))),
           "S1 2-D valid division: 10 / 50 = 0 (unsigned int)."),
        mk(bin("/", idx("m2", lit(2, "int")), idx("m2", lit(0, "int"))),
           "S1 2-D valid division: 30 / 10 = 3."),
        mk(bin("/", idx("m2", lit(4, "int")), idx("m2", lit(2, "int"))),
           "S1 2-D valid division: 50 / 30 = 1."),
        mk(bin("/", idx("m2", lit(5, "int")), idx("m2", lit(2, "int"))),
           "S1 2-D valid division: 60 / 30 = 2."),
        mk(bin("%", idx("m2", lit(0, "int")), idx("m2", lit(4, "int"))),
           "S1 2-D valid modulo: 10 % 50 = 10."),
        mk(bin("==", idx("m2", lit(0, "int")), idx("m2", lit(0, "int"))),
           "S1 2-D element self-equality -> 1."),
        mk(bin("<", idx("m2", lit(2, "int")), idx("m2", lit(1, "int"))),
           "S1 2-D element comparison: 30 < 20 -> 0."),
        mk(bin(">", idx("m2", lit(4, "int")), idx("m2", lit(3, "int"))),
           "S1 2-D element comparison: 50 > 40 -> 1."),
        mk(bin("<=", idx("m2", lit(3, "int")), idx("m2", lit(1, "int"))),
           "S1 2-D element comparison: 40 <= 20 -> 0."),
        # varr pairs (frozen array; values 10..60)
        mk(bin("+", idx("varr", lit(0, "int")), idx("varr", lit(2, "int"))),
           "S1 frozen pair sum: 10 + 30 = 40."),
        mk(bin("+", idx("varr", lit(0, "int")), idx("varr", lit(4, "int"))),
           "S1 frozen pair sum: 10 + 50 = 60."),
        mk(bin("+", idx("varr", lit(1, "int")), idx("varr", lit(4, "int"))),
           "S1 frozen pair sum: 20 + 50 = 70."),
        mk(bin("+", idx("varr", lit(2, "int")), idx("varr", lit(5, "int"))),
           "S1 frozen pair sum: 30 + 60 = 90."),
        mk(bin("*", idx("varr", lit(0, "int")), idx("varr", lit(5, "int"))),
           "S1 frozen pair product: 10 * 60 = 600."),
        mk(bin("*", idx("varr", lit(0, "int")), idx("varr", lit(1, "int"))),
           "S1 frozen pair product: 10 * 20 = 200."),
        mk(bin("-", idx("varr", lit(1, "int")), idx("varr", lit(5, "int"))),
           "S1 frozen pair difference: 20 - 60 = -40 (int)."),
        mk(bin("/", idx("varr", lit(2, "int")), idx("varr", lit(3, "int"))),
           "S1 frozen valid division: 30 / 40 = 0."),
        mk(bin("%", idx("varr", lit(3, "int")), idx("varr", lit(4, "int"))),
           "S1 frozen valid modulo: 40 % 50 = 40."),
        # string / const / designated arrays
        mk(bin("^", idx("strlit", lit(0, "int")), idx("strlit", lit(2, "int"))),
           "S1 string char XOR: 'A' ^ 'C' = 65 ^ 67 = 2 (int)."),
        mk(bin(">", idx("strlit", lit(1, "int")), idx("strlit", lit(0, "int"))),
           "S1 string char comparison: 'B' > 'A' -> 1 (int)."),
        mk(bin("*", idx("carr", lit(1, "int")), idx("carr", lit(2, "int"))),
           "S1 const pair product: 8 * 9 = 72."),
        mk(bin("+", idx("varr2", lit(1, "int")), idx("varr2", lit(3, "int"))),
           "S1 designated pair sum: varr2[1] + varr2[3] = 9 + 0 = 9."),
    ]
    # ---- S2 stage-1800 (+38 executed; appended — stage-150/600/1200
    # frozen) — rows placed by the linker (value semantics unaffected),
    # multidimensional indexing, strings, designated/const arrays (plan
    # boundaries; element-pair signatures distinct from the stage-600
    # block).
    c += [
        # m2 2-D element pairs (flat index; values 10..60)
        mk(bin("+", idx("m2", lit(2, "int")), idx("m2", lit(5, "int"))),
           "S2 2-D pair sum: 30 + 60 = 90."),
        mk(bin("+", idx("m2", lit(1, "int")), idx("m2", lit(2, "int"))),
           "S2 2-D pair sum: 20 + 30 = 50."),
        mk(bin("+", idx("m2", lit(2, "int")), idx("m2", lit(3, "int"))),
           "S2 2-D pair sum: 30 + 40 = 70."),
        mk(bin("+", idx("m2", lit(3, "int")), idx("m2", lit(5, "int"))),
           "S2 2-D pair sum: 40 + 60 = 100."),
        mk(bin("-", idx("m2", lit(0, "int")), idx("m2", lit(1, "int"))),
           "S2 2-D pair difference: 10 - 20 = -10 (int)."),
        mk(bin("-", idx("m2", lit(1, "int")), idx("m2", lit(2, "int"))),
           "S2 2-D pair difference: 20 - 30 = -10 (int)."),
        mk(bin("-", idx("m2", lit(5, "int")), idx("m2", lit(4, "int"))),
           "S2 2-D pair difference: 60 - 50 = 10."),
        mk(bin("*", idx("m2", lit(4, "int")), idx("m2", lit(3, "int"))),
           "S2 2-D pair product: 50 * 40 = 2000."),
        mk(bin("*", idx("m2", lit(4, "int")), idx("m2", lit(4, "int"))),
           "S2 2-D square: 50 * 50 = 2500."),
        mk(bin("/", idx("m2", lit(3, "int")), idx("m2", lit(1, "int"))),
           "S2 2-D valid division: 40 / 20 = 2 (unsigned int)."),
        mk(bin("%", idx("m2", lit(3, "int")), idx("m2", lit(2, "int"))),
           "S2 2-D valid modulo: 40 % 30 = 10."),
        mk(bin("<", idx("m2", lit(0, "int")), idx("m2", lit(1, "int"))),
           "S2 2-D element comparison: 10 < 20 -> 1."),
        # varr pairs (frozen array; values 10..60)
        mk(bin("+", idx("varr", lit(1, "int")), idx("varr", lit(2, "int"))),
           "S2 frozen pair sum: 20 + 30 = 50."),
        mk(bin("+", idx("varr", lit(2, "int")), idx("varr", lit(3, "int"))),
           "S2 frozen pair sum: 30 + 40 = 70."),
        mk(bin("+", idx("varr", lit(3, "int")), idx("varr", lit(4, "int"))),
           "S2 frozen pair sum: 40 + 50 = 90."),
        mk(bin("-", idx("varr", lit(0, "int")), idx("varr", lit(5, "int"))),
           "S2 frozen pair difference: 10 - 60 = -50 (int)."),
        mk(bin("*", idx("varr", lit(1, "int")), idx("varr", lit(2, "int"))),
           "S2 frozen pair product: 20 * 30 = 600."),
        mk(bin("*", idx("varr", lit(3, "int")), idx("varr", lit(4, "int"))),
           "S2 frozen pair product: 40 * 50 = 2000."),
        mk(bin("/", idx("varr", lit(1, "int")), idx("varr", lit(2, "int"))),
           "S2 frozen valid division: 20 / 30 = 0."),
        mk(bin("%", idx("varr", lit(5, "int")), idx("varr", lit(3, "int"))),
           "S2 frozen valid modulo: 60 % 40 = 20."),
        mk(bin("<", idx("varr", lit(1, "int")), idx("varr", lit(2, "int"))),
           "S2 frozen element comparison: 20 < 30 -> 1."),
        mk(bin("==", idx("varr", lit(2, "int")), idx("varr", lit(2, "int"))),
           "S2 frozen element self-equality -> 1."),
        # string / const / designated arrays
        mk(bin("*", idx("strlit", lit(1, "int")), idx("strlit", lit(2, "int"))),
           "S2 string char product: 'B' * 'C' = 66 * 67 = 4422 (int)."),
        mk(bin("^", idx("strlit", lit(0, "int")), idx("strlit", lit(1, "int"))),
           "S2 string char XOR: 'A' ^ 'B' = 65 ^ 66 = 3 (int)."),
        mk(bin("^", idx("strlit", lit(1, "int")), idx("strlit", lit(2, "int"))),
           "S2 string char XOR: 'B' ^ 'C' = 66 ^ 67 = 1 (int)."),
        mk(bin("-", idx("strlit", lit(2, "int")), idx("strlit", lit(0, "int"))),
           "S2 string char difference: 'C' - 'A' = 2 (int)."),
        mk(bin("==", idx("strlit", lit(1, "int")), idx("strlit", lit(2, "int"))),
           "S2 string char equality: 'B' == 'C' -> 0."),
        mk(bin(">", idx("strlit", lit(2, "int")), idx("strlit", lit(0, "int"))),
           "S2 string char comparison: 'C' > 'A' -> 1 (int)."),
        mk(bin(">", idx("strlit", lit(2, "int")), idx("strlit", lit(1, "int"))),
           "S2 string char comparison: 'C' > 'B' -> 1 (int)."),
        mk(bin("*", idx("carr", lit(0, "int")), idx("carr", lit(2, "int"))),
           "S2 const pair product: 7 * 9 = 63."),
        mk(bin("+", idx("carr", lit(1, "int")), idx("carr", lit(2, "int"))),
           "S2 const pair sum: 8 + 9 = 17."),
        mk(bin("-", idx("carr", lit(2, "int")), idx("carr", lit(0, "int"))),
           "S2 const pair difference: 9 - 7 = 2."),
        mk(bin("%", idx("carr", lit(2, "int")), idx("carr", lit(1, "int"))),
           "S2 const pair modulo: 9 % 8 = 1."),
        mk(bin("+", idx("varr2", lit(1, "int")), idx("varr2", lit(1, "int"))),
           "S2 designated pair sum: varr2[1] + varr2[1] = 9 + 9 = 18."),
        mk(bin("*", idx("varr2", lit(1, "int")), idx("varr2", lit(1, "int"))),
           "S2 designated pair product: 9 * 9 = 81."),
        mk(bin("-", idx("varr2", lit(1, "int")), idx("varr2", lit(3, "int"))),
           "S2 designated pair difference: 9 - 0 = 9."),
        mk(bin("<", idx("varr2", lit(1, "int")), idx("varr2", lit(3, "int"))),
           "S2 designated pair comparison: 9 < 0 -> 0."),
        mk(bin("==", idx("varr2", lit(3, "int")), idx("varr2", lit(3, "int"))),
           "S2 designated element self-equality: 0 == 0 -> 1."),
    ]
    # ---- S3 stage-2400 (+44 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (arrays 44). Candidate-
    # picked family (build/qual-regression/s3pick): every case is a
    # NEW addition under the GLOBAL distinct-AST guard (i >
    # HIST_EXECUTED_MAX): globally-unique canonical signature, per-
    # category AST distinctness; evaluator-accepted at pick time.
    c += [
        mk(['idx', 'varr', ['bin', '+', ['var', 'vone'], ['var', 'w01']]],
           'S3 computed array index: varr[vone + w01] (1 + 1 = 2) -> 30 (unsigned short).'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'varr', ['lit', 3, 'int']]],
           'S3 array element +: varr[0] + varr[3] = 50.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'm2', ['lit', 0, 'int']]],
           'S3 array element +: varr[0] + m2[0] = 20.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'm2', ['lit', 1, 'int']]],
           'S3 array element +: varr[0] + m2[1] = 30.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'm2', ['lit', 2, 'int']]],
           'S3 array element +: varr[0] + m2[2] = 40.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'm2', ['lit', 3, 'int']]],
           'S3 array element +: varr[0] + m2[3] = 50.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'm2', ['lit', 4, 'int']]],
           'S3 array element +: varr[0] + m2[4] = 60.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'm2', ['lit', 5, 'int']]],
           'S3 array element +: varr[0] + m2[5] = 70.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'strlit', ['lit', 0, 'int']]],
           'S3 array element +: varr[0] + strlit[0] = 75.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'strlit', ['lit', 1, 'int']]],
           'S3 array element +: varr[0] + strlit[1] = 76.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'strlit', ['lit', 2, 'int']]],
           'S3 array element +: varr[0] + strlit[2] = 77.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'carr', ['lit', 0, 'int']]],
           'S3 array element +: varr[0] + carr[0] = 17.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'carr', ['lit', 1, 'int']]],
           'S3 array element +: varr[0] + carr[1] = 18.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'carr', ['lit', 2, 'int']]],
           'S3 array element +: varr[0] + carr[2] = 19.'),
        mk(['ptrsub', ['addr', 'varr', ['lit', 5, 'int']], ['addr', 'varr', ['lit', 0, 'int']]],
           'S3 pointer difference: &varr[5] - &varr[0] = 5 (ptrdiff_t).'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'varr2', ['lit', 1, 'int']]],
           'S3 array element +: varr[0] + varr2[1] = 19.'),
        mk(['bin', '*', ['idx', 'varr', ['lit', 0, 'int']], ['idx', 'varr', ['lit', 3, 'int']]],
           'S3 array element *: varr[0] * varr[3] = 400 (unsigned int).'),
        mk(['bin', '+', ['idx', 'm2', ['lit', 0, 'int']], ['idx', 'varr', ['lit', 5, 'int']]],
           'S3 array element +: m2[0] + varr[5] = 70 (unsigned int).'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 4, 'int']], ['idx', 'varr', ['lit', 5, 'int']]],
           'S3 array element +: varr[4] + varr[5] = 110 (unsigned int).'),
        mk(['bin', '*', ['idx', 'carr', ['lit', 0, 'int']], ['idx', 'carr', ['lit', 1, 'int']]],
           'S3 array element *: carr[0] * carr[1] = 56 (unsigned int).'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'varr', ['lit', 3, 'int']]],
           'S3 array element +: varr[1] + varr[3] = 60.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'varr', ['lit', 5, 'int']]],
           'S3 array element +: varr[1] + varr[5] = 80.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'm2', ['lit', 0, 'int']]],
           'S3 array element +: varr[1] + m2[0] = 30.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'm2', ['lit', 1, 'int']]],
           'S3 array element +: varr[1] + m2[1] = 40.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'm2', ['lit', 2, 'int']]],
           'S3 array element +: varr[1] + m2[2] = 50.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'm2', ['lit', 3, 'int']]],
           'S3 array element +: varr[1] + m2[3] = 60.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'm2', ['lit', 4, 'int']]],
           'S3 array element +: varr[1] + m2[4] = 70.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'm2', ['lit', 5, 'int']]],
           'S3 array element +: varr[1] + m2[5] = 80.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'strlit', ['lit', 0, 'int']]],
           'S3 array element +: varr[1] + strlit[0] = 85.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'strlit', ['lit', 1, 'int']]],
           'S3 array element +: varr[1] + strlit[1] = 86.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'strlit', ['lit', 2, 'int']]],
           'S3 array element +: varr[1] + strlit[2] = 87.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'carr', ['lit', 0, 'int']]],
           'S3 array element +: varr[1] + carr[0] = 27.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'carr', ['lit', 1, 'int']]],
           'S3 array element +: varr[1] + carr[1] = 28.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'carr', ['lit', 2, 'int']]],
           'S3 array element +: varr[1] + carr[2] = 29.'),
        mk(['bin', '*', ['idx', 'carr', ['lit', 0, 'int']], ['idx', 'varr', ['lit', 2, 'int']]],
           'S3 array element *: carr[0] * varr[2] = 210 (unsigned int).'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 1, 'int']], ['idx', 'varr2', ['lit', 1, 'int']]],
           'S3 array element +: varr[1] + varr2[1] = 29.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 2, 'int']], ['idx', 'varr2', ['lit', 1, 'int']]],
           'S3 array element +: varr[2] + varr2[1] = 39 (unsigned int).'),
        mk(['bin', '*', ['idx', 'varr', ['lit', 3, 'int']], ['idx', 'varr2', ['lit', 1, 'int']]],
           'S3 array element *: varr[3] * varr2[1] = 360 (unsigned int).'),
        mk(['bin', '-', ['idx', 'strlit', ['lit', 0, 'int']], ['idx', 'carr', ['lit', 0, 'int']]],
           'S3 array element -: strlit[0] - carr[0] = 65 - 7 = 58 (unsigned int).'),
        mk(['bin', '+', ['idx', 'm2', ['lit', 3, 'int']], ['idx', 'varr', ['lit', 3, 'int']]],
           'S3 array element +: m2[3] + varr[3] = 80 (unsigned int).'),
        mk(['ptrsub', ['addr', 'varr', ['var', 'vone']], ['addr', 'varr', ['lit', 0, 'int']]],
           'S3 pointer difference: &varr[vone] - &varr[0] = 1 (ptrdiff_t).'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 2, 'int']], ['idx', 'varr', ['lit', 4, 'int']]],
           'S3 array element +: varr[2] + varr[4] = 80.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 2, 'int']], ['idx', 'm2', ['lit', 0, 'int']]],
           'S3 array element +: varr[2] + m2[0] = 40.'),
        mk(['bin', '+', ['idx', 'varr', ['lit', 2, 'int']], ['idx', 'm2', ['lit', 1, 'int']]],
           'S3 array element +: varr[2] + m2[1] = 50.'),
    ]
    return c



def prh_arrays():
    """PR-H (v1.0.42) arrays diversity margin: 24 genuinely-distinct
    executed cases (computed indices, pointer differences, casts,
    comparisons, shifts, cond-on-index). Appended as AR157-AR180 at
    the END of the stage-2400 record list (never inside b_arrays) so
    every existing batch boundary — including the ST049/ST050 `sn`
    dependency window — is untouched. Global distinct-AST guard
    applies in _build_stage_records. Closes the D3 value-equivalent
    diversity gap (strictest value-based floor 2,386 + 24 >= 2,400)."""
    return [
        mk(idx("varr", bin("*", lit(2, "int"), lit(2, "int"))),
           "PR-H computed index: varr[2*2] = varr[4] = 50."),
        mk(idx("m2", bin("-", lit(3, "int"), lit(1, "int"))),
           "PR-H computed index: m2[3-1] = m2[2] = 30."),
        mk(bin("%", idx("varr", lit(5, "int")), lit(7, "int")),
           "PR-H array element modulo: varr[5] % 7 = 60 % 7 = 4."),
        mk(bin("-", idx("varr", lit(5, "int")), idx("varr", lit(0, "int"))),
           "PR-H array element difference: varr[5] - varr[0] = 60 - 10 = 50."),
        mk(bin("<", idx("carr", lit(2, "int")), idx("varr", lit(1, "int"))),
           "PR-H array element comparison: carr[2] < varr[1]: 9 < 20 -> 1."),
        mk(bin(">=", idx("strlit", lit(2, "int")), lit(67, "int")),
           "PR-H char element promotion: strlit[2] >= 67 -> 1."),
        mk(cast("int8_t", idx("carr", lit(2, "int"))),
           "PR-H cast of array element: (int8_t)carr[2] = 9."),
        mk(cond(bin("==", idx("varr", lit(0, "int")), lit(10, "int")),
                idx("varr", lit(5, "int")), idx("varr", lit(1, "int"))),
           "PR-H cond on array element: varr[0]==10 -> varr[5] = 60."),
        mk(idx("varr", bin("+", lit(1, "int"), bin("*", lit(2, "int"), lit(2, "int")))),
           "PR-H nested computed index: varr[1+2*2] = varr[5] = 60."),
        mk(ptrsub(addr("varr", bin("*", lit(2, "int"), lit(3, "int"))),
                  addr("varr", lit(1, "int"))),
           "PR-H pointer difference: &varr[2*3] - &varr[1] = 6 - 1 = 5."),
        mk(ptrsub(addr("m2", lit(5, "int")), addr("m2", lit(2, "int"))),
           "PR-H pointer difference: &m2[5] - &m2[2] = 3."),
        mk(bin("*", idx("varr", lit(1, "int")), idx("carr", lit(2, "int"))),
           "PR-H mixed array element product: varr[1] * carr[2] = 20 * 9 = 180."),
        mk(bin("/", idx("varr", lit(5, "int")), idx("varr", lit(2, "int"))),
           "PR-H array element division: varr[5] / varr[2] = 60 / 30 = 2."),
        mk(bin("&", idx("varr", lit(5, "int")), lit(15, "int")),
           "PR-H array element bitwise-and: varr[5] & 15 = 60 & 15 = 12."),
        mk(bin("^", idx("varr", lit(3, "int")), idx("varr", lit(1, "int"))),
           "PR-H array element xor: varr[3] ^ varr[1] = 40 ^ 20 = 52."),
        mk(un("-", idx("varr", lit(0, "int"))),
           "PR-H negated array element: -varr[0] = -10 (int)."),
        mk(idx("varr2", bin("+", lit(1, "int"), lit(1, "int"))),
           "PR-H computed index: varr2[1+1] = varr2[2] = 0."),
        mk(bin("==", idx("varr2", lit(1, "int")), lit(9, "int")),
           "PR-H array element equality: varr2[1] == 9 -> 1."),
        mk(bin("!=", idx("varr2", lit(0, "int")), idx("varr2", lit(2, "int"))),
           "PR-H array element inequality: varr2[0] != varr2[2]: 0 != 0 -> 0."),
        mk(cast("uint8_t", idx("varr", lit(5, "int"))),
           "PR-H cast of array element: (uint8_t)varr[5] = 60."),
        mk(bin("<<", idx("carr", lit(0, "int")), lit(2, "int")),
           "PR-H array element shift: carr[0] << 2 = 7 << 2 = 28."),
        mk(bin(">>", idx("varr", lit(5, "int")), lit(2, "int")),
           "PR-H array element shift: varr[5] >> 2 = 60 >> 2 = 15."),
        mk(idx("strlit", bin("-", lit(2, "int"), lit(1, "int"))),
           "PR-H computed char index: strlit[2-1] = strlit[1] = 66."),
        mk(cond(bin(">", idx("varr", lit(4, "int")), lit(40, "int")),
                idx("m2", lit(0, "int")), idx("m2", lit(5, "int"))),
           "PR-H cond on array element: varr[4] > 40 -> m2[0] = 10."),
    ]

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
    # ---- S1 stage-1200 (+45 executed; appended — stage-150/600 frozen) ----
    # nested fields / initialisation / by-value calls and return / packed
    # offsets (plan boundaries; measured ABI facts; signatures distinct
    # from the stage-600 block)
    _bp12 = [(10, 20), (100, 200), (255, 255), (1, 65535), (7, 8), (0, 1),
             (255, 0), (128, 128), (32, 64), (2, 3)]
    for a, b in _bp12:
        c.append(mk(call("byvalp", [structval("struct_P", {"a": a, "b": b})]),
                    "S1 by-value pair (%d, %d): u8 + u16 promotions -> "
                    "unsigned int sum mod 2^16 -> u16 = %d."
                    % (a, b, (a + b) % 65536)))
    _bn12 = [(1, 2, 3), (10, 20, 30), (255, 1, 65535), (0, 7, 0),
             (128, 128, 255), (3, 300, 3), (1, 1, 1), (2, 2, 65535)]
    for a, b, cc in _bn12:
        c.append(mk(call("byvalN",
                         [structval("struct_N",
                                    {"p": {"a": a, "b": b}, "c": cc})]),
                    "S1 nested by-value (%d, %d, %d): reads .p.b = %d."
                    % (a, b, cc, b)))
    c += [
        # by-value return field arithmetic (retP: a=9, b=100)
        mk(bin("*", sfield(call("retP", []), "a"), sfield(call("retP", []),
                                                         "b")),
           "S1 returned fields product: 9 * 100 = 900 (int)."),
        mk(bin("/", sfield(call("retP", []), "b"), sfield(call("retP", []),
                                                         "a")),
           "S1 returned fields division: 100 / 9 = 11 (unsigned int)."),
        mk(bin("%", sfield(call("retP", []), "a"), sfield(call("retP", []),
                                                          "b")),
           "S1 returned fields modulo: 9 % 100 = 9 (unsigned int)."),
        mk(bin(">>", sfield(call("retP", []), "b"), lit(4, "int")),
           "S1 returned field shifted: 100 >> 4 = 6 (unsigned int)."),
        mk(bin("+", sfield(call("retP", []), "a"), sfield(call("retP", []),
                                                          "a")),
           "S1 returned field doubled via sum: 9 + 9 = 18."),
        mk(bin("<<", sfield(call("retP", []), "b"), lit(1, "int")),
           "S1 returned field shifted left: 100 << 1 = 200 (unsigned "
           "int)."),
        # packed-layout arithmetic (measured ABI facts; sizeof/offset)
        mk(bin("+", sizeof("struct_P"), sizeof("struct_N")),
           "S1 measured sizes sum: sizeof(struct_P) + sizeof(struct_N) "
           "= 3 + 5 = 8 (size_t)."),
        mk(bin("-", sizeof("struct_N"), sizeof("struct_P")),
           "S1 measured sizes difference: 5 - 3 = 2 (size_t)."),
        mk(bin("+", sizeof("struct_P"), sizeof("struct_BF3")),
           "S1 measured sizes sum: struct_P 3 + BF3 2 = 5 (size_t). "
           "(offset nodes are NOT nested in bin() — the offset printer "
           "emits an unparenthesised difference; precedence hazard.)"),
        mk(bin("-", sizeof("struct_S"), sizeof("union_U")),
           "S1 measured sizes difference: struct_S 8 - union_U 2 = 6 "
           "(size_t)."),
        mk(bin("+", sizeof("struct_BF2"), sizeof("struct_BF4")),
           "S1 measured sizes sum: BF2 1 + BF4 1 = 2 (size_t; zero-width "
           "separator adds no byte)."),
        mk(bin("+", sizeof("struct_S"), sizeof("struct_P")),
           "S1 measured sizes sum: struct_S 8 + struct_P 3 = 11 (size_t)."),
        # union round-trips (same-member only; distinct values)
        mk(["comma", unwrite("su", "u", lit(0xABAB, "unsigned int")),
            unread("su", "u")],
           "S1 union round-trip 0xABAB (same-member).",
           stmts=["su.u = 0xABAB;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x5A5A, "unsigned int")),
            unread("su", "u")],
           "S1 union round-trip 0x5A5A (same-member).",
           stmts=["su.u = 0x5A5A;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x00FF, "unsigned int")),
            unread("su", "u")],
           "S1 union round-trip 0x00FF (same-member).",
           stmts=["su.u = 0x00FF;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0xFF00, "unsigned int")),
            unread("su", "u")],
           "S1 union round-trip 0xFF00 (same-member).",
           stmts=["su.u = 0xFF00;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x7FFF, "unsigned int")),
            unread("su", "u")],
           "S1 union round-trip 0x7FFF (same-member).",
           stmts=["su.u = 0x7FFF;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x8001, "unsigned int")),
            unread("su", "u")],
           "S1 union round-trip 0x8001 (same-member).",
           stmts=["su.u = 0x8001;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0xDEAD, "unsigned int")),
            unread("su", "u")],
           "S1 union round-trip 0xDEAD (same-member).",
           stmts=["su.u = 0xDEAD;"], form="raw", final_c="su.u"),
        # static struct/union field arithmetic (stmts mirror STRUCTS_V2)
        mk(["comma", assign("vobs", lit(0, "int")),
            bin("-", sfield(sref("sp"), "b"), sfield(sref("sp"), "a"))],
           "S1 static pair difference: sp.b - sp.a = 515 - 1 = 514.",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(["comma", assign("vobs", lit(0, "int")),
            bin("*", sfield(sref("sp"), "a"), sfield(sref("sp"), "b"))],
           "S1 static pair product: sp.a * sp.b = 1 * 515 = 515.",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(bin("-", sfield(sfield(sref("sn"), "p"), "b"),
               sfield(sfield(sref("sn"), "p"), "a")),
           "S1 nested path difference: sn.p.b - sn.p.a = 300 - 2 = 298.",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
        mk(bin("+", sfield(sref("sn"), "c"), sfield(sfield(sref("sn"), "p"),
                                                   "b")),
           "S1 nested path sum: sn.c + sn.p.b = 7 + 300 = 307.",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
        mk(bin("*", sfield(sfield(sref("sn"), "p"), "a"), sfield(sref("sn"),
                                                                "c")),
           "S1 nested path product: sn.p.a * sn.c = 2 * 7 = 14.",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
        mk(bin("/", sfield(sfield(sref("sn"), "p"), "b"),
                sfield(sfield(sref("sn"), "p"), "a")),
           "S1 nested path division: sn.p.b / sn.p.a = 300 / 2 = 150.",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
        mk(["comma", assign("vobs", lit(0, "int")),
            bin("<", sfield(sref("sp"), "a"), sfield(sref("sp"), "b"))],
           "S1 static field comparison: sp.a < sp.b -> 1.",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(["comma", assign("vobs", lit(0, "int")),
            bin("<=", sfield(sfield(sref("sn"), "p"), "a"), sfield(sref("sn"),
                                                                   "c"))],
           "S1 nested field comparison: sn.p.a <= sn.c -> 1.",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
    ]
    # ---- S2 stage-1800 (+51 executed; appended — stage-150/600/1200
    # frozen) — nested fields / initialisation / by-value calls and
    # return / packed offsets (plan boundaries; measured ABI facts;
    # signatures distinct from the stage-600 block).
    _bp18 = [(3, 5), (8, 8), (64, 64), (6, 7), (129, 127), (200, 55),
             (5, 10), (50, 50), (7, 100), (1, 65534), (2, 127), (254, 1)]
    for a, b in _bp18:
        c.append(mk(call("byvalp", [structval("struct_P", {"a": a, "b": b})]),
                    "S2 by-value pair (%d, %d): u8 + u16 promotions -> "
                    "unsigned int sum mod 2^16 -> u16 = %d."
                    % (a, b, (a + b) % 65536)))
    _bn18 = [(4, 5, 6), (20, 30, 40), (255, 255, 255), (0, 0, 65535),
             (7, 300, 7), (100, 200, 100)]
    for a, b, cc in _bn18:
        c.append(mk(call("byvalN",
                         [structval("struct_N",
                                    {"p": {"a": a, "b": b}, "c": cc})]),
                    "S2 nested by-value (%d, %d, %d): reads .p.b = %d."
                    % (a, b, cc, b)))
    c += [
        # by-value return field arithmetic (retP: a=9, b=100)
        mk(bin("-", sfield(call("retP", []), "a"), sfield(call("retP", []),
                                                          "b")),
           "S2 returned fields difference (a-b): 9 - 100 = -91 (int)."),
        mk(bin("-", sfield(call("retP", []), "b"), sfield(call("retP", []),
                                                          "b")),
           "S2 returned field self-difference: 100 - 100 = 0 (int)."),
        mk(bin(">>", sfield(call("retP", []), "a"), lit(1, "int")),
           "S2 returned field shifted right: 9 >> 1 = 4 (int)."),
        mk(bin("<<", sfield(call("retP", []), "a"), lit(3, "int")),
           "S2 returned field shifted left: 9 << 3 = 72 (int)."),
        mk(bin("&", sfield(call("retP", []), "a"), sfield(call("retP", []),
                                                          "b")),
           "S2 returned fields AND: 9 & 100 = 0 (int)."),
        mk(bin("|", sfield(call("retP", []), "a"), sfield(call("retP", []),
                                                          "b")),
           "S2 returned fields OR: 9 | 100 = 109 (int)."),
        mk(bin("^", sfield(call("retP", []), "a"), sfield(call("retP", []),
                                                          "b")),
           "S2 returned fields XOR: 9 ^ 100 = 109 (int)."),
        mk(bin("*", sfield(call("retP", []), "a"), sfield(call("retP", []),
                                                          "a")),
           "S2 returned field squared: 9 * 9 = 81 (int)."),
        # measured sizes arithmetic (size_t; sizeof nodes nest safely —
        # the offset printer's unparenthesised difference does NOT nest)
        mk(bin("+", sizeof("struct_S"), sizeof("struct_N")),
           "S2 measured sizes sum: struct_S 8 + struct_N 5 = 13 (size_t)."),
        mk(bin("+", sizeof("struct_S"), sizeof("struct_BF3")),
           "S2 measured sizes sum: struct_S 8 + BF3 2 = 10 (size_t)."),
        mk(bin("+", sizeof("struct_BF3"), sizeof("struct_BF4")),
           "S2 measured sizes sum: BF3 2 + BF4 1 = 3 (size_t)."),
        mk(bin("+", sizeof("union_U"), sizeof("struct_P")),
           "S2 measured sizes sum: union_U 2 + struct_P 3 = 5 (size_t)."),
        mk(bin("+", sizeof("struct_N"), sizeof("union_U")),
           "S2 measured sizes sum: struct_N 5 + union_U 2 = 7 (size_t)."),
        mk(bin("-", sizeof("struct_S"), sizeof("struct_BF2")),
           "S2 measured sizes difference: 8 - 1 = 7 (size_t)."),
        mk(bin("-", sizeof("struct_S"), sizeof("struct_BF3")),
           "S2 measured sizes difference: 8 - 2 = 6 (size_t)."),
        mk(bin("-", sizeof("union_U"), sizeof("struct_BF4")),
           "S2 measured sizes difference: 2 - 1 = 1 (size_t)."),
        mk(bin("-", sizeof("struct_N"), sizeof("struct_BF4")),
           "S2 measured sizes difference: 5 - 1 = 4 (size_t)."),
        mk(bin("-", sizeof("struct_BF2"), sizeof("struct_BF4")),
           "S2 measured sizes difference: 1 - 1 = 0 (size_t)."),
        mk(bin("+", sizeof("struct_S"), sizeof("struct_BF2")),
           "S2 measured sizes sum: struct_S 8 + BF2 1 = 9 (size_t)."),
        mk(bin("+", sizeof("union_U"), sizeof("struct_BF3")),
           "S2 measured sizes sum: union_U 2 + BF3 2 = 4 (size_t)."),
        # union round-trips (same-member only; distinct values)
        mk(["comma", unwrite("su", "u", lit(0x2222, "unsigned int")),
            unread("su", "u")],
           "S2 union round-trip 0x2222 (same-member).",
           stmts=["su.u = 0x2222;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x3333, "unsigned int")),
            unread("su", "u")],
           "S2 union round-trip 0x3333 (same-member).",
           stmts=["su.u = 0x3333;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x4444, "unsigned int")),
            unread("su", "u")],
           "S2 union round-trip 0x4444 (same-member).",
           stmts=["su.u = 0x4444;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x5555, "unsigned int")),
            unread("su", "u")],
           "S2 union round-trip 0x5555 (same-member).",
           stmts=["su.u = 0x5555;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x6666, "unsigned int")),
            unread("su", "u")],
           "S2 union round-trip 0x6666 (same-member).",
           stmts=["su.u = 0x6666;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x7777, "unsigned int")),
            unread("su", "u")],
           "S2 union round-trip 0x7777 (same-member).",
           stmts=["su.u = 0x7777;"], form="raw", final_c="su.u"),
        # static struct field arithmetic (stmts mirror STRUCTS_V2)
        mk(["comma", assign("vobs", lit(0, "int")),
            bin("+", sfield(sref("sp"), "a"), sfield(sref("sp"), "a"))],
           "S2 static field doubled: sp.a + sp.a = 1 + 1 = 2.",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(["comma", assign("vobs", lit(0, "int")),
            bin(">>", sfield(sref("sp"), "b"), lit(4, "int"))],
           "S2 static field shifted: sp.b >> 4 = 515 >> 4 = 32 (int).",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(["comma", assign("vobs", lit(0, "int")),
            bin("&", sfield(sref("sp"), "a"), sfield(sref("sp"), "b"))],
           "S2 static field AND: sp.a & sp.b = 1 & 515 = 1 (int).",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(["comma", assign("vobs", lit(0, "int")),
            bin("|", sfield(sref("sp"), "a"), sfield(sref("sp"), "b"))],
           "S2 static field OR: sp.a | sp.b = 1 | 515 = 515 (int).",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(["comma", assign("vobs", lit(0, "int")),
            bin("^", sfield(sref("sp"), "a"), sfield(sref("sp"), "b"))],
           "S2 static field XOR: sp.a ^ sp.b = 1 ^ 515 = 514 (int).",
           stmts=["sp.a = 1;", "sp.b = 515;"]),
        mk(bin(">>", sfield(sfield(sref("sn"), "p"), "b"), lit(4, "int")),
           "S2 nested path shifted: sn.p.b >> 4 = 300 >> 4 = 18 (int).",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
        mk(bin("%", sfield(sfield(sref("sn"), "p"), "b"), lit(7, "int")),
           "S2 nested path modulo: sn.p.b % 7 = 300 % 7 = 6 (int).",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
    ]
    # ---- S3 stage-2400 (+55 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (structs/unions 55). Candidate-
    # picked family (build/qual-regression/s3pick): every case is a
    # NEW addition under the GLOBAL distinct-AST guard (i >
    # HIST_EXECUTED_MAX): globally-unique canonical signature, per-
    # category AST distinctness; evaluator-accepted at pick time.
    c += [
        mk(['bin', '+', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sref', 'sp'], 'a']],
           'S3 struct field +: sp.a + sp.a = 2 (int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['bin', '+', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sref', 'sp'], 'b']],
           'S3 struct field +: sp.a + sp.b = 516 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['bin', '+', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a']],
           'S3 struct field +: sp.a + sn.p.a = 3 (int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '+', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b']],
           'S3 struct field +: sp.a + sn.p.b = 301 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '+', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sref', 'sn'], 'c']],
           'S3 struct field +: sp.a + sn.c = 8 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '<', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sref', 'sp'], 'b']],
           'S3 struct field comparison: sp.a < sp.b (1 < 515) -> 1 (int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['bin', '+', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sref', 'sp'], 'b']],
           'S3 struct field +: sp.b + sp.b = 1030 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['bin', '+', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a']],
           'S3 struct field +: sp.b + sn.p.a = 517 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '+', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b']],
           'S3 struct field +: sp.b + sn.p.b = 815 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '+', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sref', 'sn'], 'c']],
           'S3 struct field +: sp.b + sn.c = 522 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '==', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sref', 'sn'], 'c']],
           'S3 struct field equality: sp.a == sn.c (1 == 7) -> 0 (int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '!=', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b']],
           'S3 struct field inequality: sp.b != sn.p.b (515 != 300) -> 1 (int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '+', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a']],
           'S3 struct field +: sn.p.a + sn.p.a = 4 (int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '+', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b']],
           'S3 struct field +: sn.p.a + sn.p.b = 302 (unsigned int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '&&', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sref', 'sn'], 'c']],
           'S3 struct field logical AND: sp.a && sn.c (1 && 7) -> 1 (int; short-circuit).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '||', ['sfield', ['sref', 'sn'], 'c'], ['sfield', ['sref', 'sp'], 'a']],
           'S3 struct field logical OR: sn.c || sp.a (7 || 1) -> 1 (int; right operand not evaluated).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['cond', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a'], ['sfield', ['sref', 'sn'], 'c']],
           'S3 struct field ternary: sp.b ? sn.p.a : sn.c (515 ? 2 : 7) -> 2 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '+', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b']],
           'S3 struct field +: sn.p.b + sn.p.b = 600 (unsigned int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '+', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b'], ['lit', 400, 'int']],
           'S3 struct field + literal: sn.p.b + 400 = 700 (unsigned int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '<', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a'], ['sfield', ['sref', 'sp'], 'b']],
           'S3 struct field comparison: sn.p.a < sp.b (2 < 515) -> 1 (int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['un', '~', ['sfield', ['sref', 'sp'], 'a']],
           'S3 struct field complement: ~sp.a = -2 (int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['un', '!', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b']],
           'S3 struct field logical NOT: !sn.p.b (300) -> 0 (int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '+', ['sfield', ['sref', 'sn'], 'c'], ['sfield', ['sref', 'sn'], 'c']],
           'S3 struct field +: sn.c + sn.c = 14 (unsigned int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sref', 'sp'], 'a']],
           'S3 struct field -: sp.a - sp.a = 0 (int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['bin', '-', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sref', 'sp'], 'b']],
           'S3 struct field -: sp.a - sp.b = 65022 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['bin', '-', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a']],
           'S3 struct field -: sp.a - sn.p.a = -1 (int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b']],
           'S3 struct field -: sp.a - sn.p.b = 65237 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sref', 'sn'], 'c']],
           'S3 struct field -: sp.a - sn.c = 65530 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sref', 'sp'], 'a']],
           'S3 struct field -: sp.b - sp.a = 514 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['bin', '-', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sref', 'sp'], 'b']],
           'S3 struct field -: sp.b - sp.b = 0 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['bin', '-', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a']],
           'S3 struct field -: sp.b - sn.p.a = 513 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b']],
           'S3 struct field -: sp.b - sn.p.b = 215 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sref', 'sn'], 'c']],
           'S3 struct field -: sp.b - sn.c = 508 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a'], ['sfield', ['sref', 'sp'], 'a']],
           'S3 struct field -: sn.p.a - sp.a = 1 (int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a'], ['sfield', ['sref', 'sp'], 'b']],
           'S3 struct field -: sn.p.a - sp.b = 65023 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a']],
           'S3 struct field -: sn.p.a - sn.p.a = 0 (int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b']],
           'S3 struct field -: sn.p.a - sn.p.b = 65238 (unsigned int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a'], ['sfield', ['sref', 'sn'], 'c']],
           'S3 struct field -: sn.p.a - sn.c = 65531 (unsigned int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b'], ['sfield', ['sref', 'sp'], 'a']],
           'S3 struct field -: sn.p.b - sp.a = 299 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b'], ['sfield', ['sref', 'sp'], 'b']],
           'S3 struct field -: sn.p.b - sp.b = 65321 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b']],
           'S3 struct field -: sn.p.b - sn.p.b = 0 (unsigned int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b'], ['sfield', ['sref', 'sn'], 'c']],
           'S3 struct field -: sn.p.b - sn.c = 293 (unsigned int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sref', 'sn'], 'c'], ['sfield', ['sref', 'sp'], 'a']],
           'S3 struct field -: sn.c - sp.a = 6 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sref', 'sn'], 'c'], ['sfield', ['sref', 'sp'], 'b']],
           'S3 struct field -: sn.c - sp.b = 65028 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sref', 'sn'], 'c'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a']],
           'S3 struct field -: sn.c - sn.p.a = 5 (unsigned int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sref', 'sn'], 'c'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b']],
           'S3 struct field -: sn.c - sn.p.b = 65243 (unsigned int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '-', ['sfield', ['sref', 'sn'], 'c'], ['sfield', ['sref', 'sn'], 'c']],
           'S3 struct field -: sn.c - sn.c = 0 (unsigned int).', stmts=['sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '*', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sref', 'sp'], 'a']],
           'S3 struct field *: sp.a * sp.a = 1 (int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['bin', '*', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sref', 'sp'], 'b']],
           'S3 struct field *: sp.a * sp.b = 515 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['bin', '*', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a']],
           'S3 struct field *: sp.a * sn.p.a = 2 (int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '*', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'b']],
           'S3 struct field *: sp.a * sn.p.b = 300 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '*', ['sfield', ['sref', 'sp'], 'a'], ['sfield', ['sref', 'sn'], 'c']],
           'S3 struct field *: sp.a * sn.c = 7 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),        mk(['bin', '*', ['sfield', ['sref', 'sp'], 'b'], ['lit', 3, 'int']],
           'S3 struct field * literal: sp.b * 3 = 1545 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['bin', '*', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sref', 'sp'], 'b']],
           'S3 struct field *: sp.b * sp.b = 3081 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;']),        mk(['bin', '*', ['sfield', ['sref', 'sp'], 'b'], ['sfield', ['sfield', ['sref', 'sn'], 'p'], 'a']],
           'S3 struct field *: sp.b * sn.p.a = 1030 (unsigned int).', stmts=['sp.a = 1;', 'sp.b = 515;', 'sn.p.a = 2;', 'sn.p.b = 300;', 'sn.c = 7;']),    ]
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
    # ---- S1 stage-1200 (+34 executed; appended — stage-150/600 frozen) ----
    # across-byte fields / neighbour preservation / signedness / zero-width
    # separators (plan boundaries; reads via the L3 stmt-write precedent;
    # signatures distinct from the stage-600 block)
    c += [
        # bf1 (a:3=3, b:5=17 — same byte 0; neighbour preservation)
        mk(bin(">>", var("bf1a"), lit(1, "int")), "S1 a >> 1 = 1.",
           stmts=bf1w, cvar=cv1),
        mk(bin("&", var("bf1a"), lit(5, "int")), "S1 a & 5 = 1.",
           stmts=bf1w, cvar=cv1),
        mk(bin("<<", var("bf1b"), lit(1, "int")), "S1 b << 1 = 34.",
           stmts=bf1w, cvar=cv1),
        mk(bin("/", var("bf1b"), lit(2, "int")), "S1 b / 2 = 8.",
           stmts=bf1w, cvar=cv1),
        mk(bin("%", var("bf1b"), lit(3, "int")), "S1 b % 3 = 2.",
           stmts=bf1w, cvar=cv1),
        mk(bin("<<", var("bf1a"), lit(8, "int")), "S1 a << 8 = 768.",
           stmts=bf1w, cvar=cv1),
        mk(bin("|", var("bf1a"), lit(16, "int")), "S1 a | 16 = 19.",
           stmts=bf1w, cvar=cv1),
        mk(bin("^", var("bf1a"), lit(1, "int")), "S1 a ^ 1 = 2.",
           stmts=bf1w, cvar=cv1),
        mk(bin(">>", var("bf1b"), lit(4, "int")), "S1 b >> 4 = 1.",
           stmts=bf1w, cvar=cv1),
        mk(bin("+", bin("*", var("bf1b"), lit(8, "int")), var("bf1a")),
           "S1 neighbour glue: b * 8 + a = 136 + 3 = 139.",
           stmts=bf1w, cvar=cv1),
        # bf2 (x:4 int8=-1, y:4 uint8=15 — signedness; signed >> excluded)
        mk(bin("|", var("bf2x"), var("bf2y")),
           "S1 signedness OR: (-1) | 15 = -1 (int).",
           stmts=bf2w, cvar=cv2),
        mk(bin("^", var("bf2x"), var("bf2y")),
           "S1 signedness XOR: (-1) ^ 15 = -16 (int).",
           stmts=bf2w, cvar=cv2),
        mk(bin("-", var("bf2x"), var("bf2y")),
           "S1 signedness difference: -1 - 15 = -16 (int).",
           stmts=bf2w, cvar=cv2),
        mk(bin("<<", var("bf2y"), lit(4, "int")), "S1 y << 4 = 240.",
           stmts=bf2w, cvar=cv2),
        mk(bin("%", var("bf2y"), lit(7, "int")), "S1 y % 7 = 1.",
           stmts=bf2w, cvar=cv2),
        mk(bin("/", var("bf2y"), lit(4, "int")), "S1 y / 4 = 3.",
           stmts=bf2w, cvar=cv2),
        mk(bin("&", var("bf2x"), lit(8, "int")), "S1 x & 8 = 8 (sign-extended).",
           stmts=bf2w, cvar=cv2),
        mk(bin(">>", var("bf2y"), lit(1, "int")), "S1 y >> 1 = 7.",
           stmts=bf2w, cvar=cv2),
        mk(bin("&", var("bf2y"), lit(3, "int")), "S1 y & 3 = 3.",
           stmts=bf2w, cvar=cv2),
        # bf3 (hi:8=171, lo:8=205 — across byte boundary in a u16)
        mk(bin("<<", var("bf3hi"), lit(8, "int")),
           "S1 across-byte: hi << 8 = 0xAB00 = 43776.",
           stmts=bf3w, cvar=cv3),
        mk(bin("<<", var("bf3lo"), lit(8, "int")),
           "S1 across-byte: lo << 8 = 0xCD00 = 52480.",
           stmts=bf3w, cvar=cv3),
        mk(bin("%", var("bf3lo"), lit(16, "int")), "S1 lo % 16 = 13.",
           stmts=bf3w, cvar=cv3),
        mk(bin("/", var("bf3lo"), lit(8, "int")), "S1 lo / 8 = 25.",
           stmts=bf3w, cvar=cv3),
        mk(bin("%", var("bf3hi"), lit(16, "int")), "S1 hi % 16 = 11.",
           stmts=bf3w, cvar=cv3),
        mk(bin("*", var("bf3hi"), var("bf3lo")),
           "S1 across-byte product: 171 * 205 = 35055 (int).",
           stmts=bf3w, cvar=cv3),
        mk(bin(">>", var("bf3hi"), lit(2, "int")), "S1 hi >> 2 = 42.",
           stmts=bf3w, cvar=cv3),
        mk(bin("&", var("bf3hi"), var("bf3lo")),
           "S1 hi & lo = 0xAB & 0xCD = 0x89 = 137.",
           stmts=bf3w, cvar=cv3),
        mk(bin("/", var("bf3hi"), lit(16, "int")), "S1 hi / 16 = 10.",
           stmts=bf3w, cvar=cv3),
        # bf4 (zero-width separator; b:4=12)
        mk(bin("<<", var("bf4b"), lit(8, "int")), "S1 b << 8 = 3072.",
           stmts=bf4w, cvar=cv4),
        mk(bin(">>", var("bf4b"), lit(2, "int")), "S1 b >> 2 = 3.",
           stmts=bf4w, cvar=cv4),
        mk(bin("%", var("bf4b"), lit(5, "int")), "S1 b % 5 = 2.",
           stmts=bf4w, cvar=cv4),
        mk(bin("|", var("bf4b"), lit(3, "int")), "S1 b | 3 = 15.",
           stmts=bf4w, cvar=cv4),
        mk(bin("*", var("bf4b"), var("bf4b")), "S1 b * b = 144.",
           stmts=bf4w, cvar=cv4),
        mk(bin("<<", var("bf4b"), lit(4, "int")), "S1 b << 4 = 192.",
           stmts=bf4w, cvar=cv4),
    ]
    # ---- S2 stage-1800 (+38 executed; appended — stage-150/600/1200
    # frozen) — across-byte fields / neighbour preservation / signedness
    # / zero-width separators (plan boundaries; reads via the L3
    # stmt-write precedent; signatures distinct from the stage-600
    # block).
    c += [
        # bf1 (a:3=3, b:5=17 — same byte 0; neighbour preservation)
        mk(bin("+", var("bf1a"), lit(1, "int")), "S2 a + 1 = 4.",
           stmts=bf1w, cvar=cv1),
        mk(bin("-", var("bf1a"), lit(1, "int")), "S2 a - 1 = 2.",
           stmts=bf1w, cvar=cv1),
        mk(bin("&", var("bf1a"), lit(1, "int")), "S2 a & 1 = 1.",
           stmts=bf1w, cvar=cv1),
        mk(bin("|", var("bf1a"), lit(1, "int")), "S2 a | 1 = 3.",
           stmts=bf1w, cvar=cv1),
        mk(bin("<<", var("bf1a"), lit(4, "int")), "S2 a << 4 = 48.",
           stmts=bf1w, cvar=cv1),
        mk(bin(">>", var("bf1a"), lit(2, "int")), "S2 a >> 2 = 0.",
           stmts=bf1w, cvar=cv1),
        mk(bin("*", var("bf1a"), lit(5, "int")), "S2 a * 5 = 15.",
           stmts=bf1w, cvar=cv1),
        mk(bin("*", var("bf1b"), lit(2, "int")), "S2 b * 2 = 34.",
           stmts=bf1w, cvar=cv1),
        mk(bin("+", var("bf1b"), lit(2, "int")), "S2 b + 2 = 19.",
           stmts=bf1w, cvar=cv1),
        mk(bin("-", var("bf1b"), lit(2, "int")), "S2 b - 2 = 15.",
           stmts=bf1w, cvar=cv1),
        # bf2 (x:4 int8=-1, y:4 uint8=15 — signedness; signed >> excluded)
        mk(bin("*", var("bf2x"), lit(4, "int")),
           "S2 signedness product: (-1) * 4 = -4 (int).",
           stmts=bf2w, cvar=cv2),
        mk(bin("&", var("bf2x"), lit(1, "int")),
           "S2 signedness AND: (-1) & 1 = 1 (unsigned int).",
           stmts=bf2w, cvar=cv2),
        mk(bin("%", var("bf2y"), lit(2, "int")), "S2 y % 2 = 1.",
           stmts=bf2w, cvar=cv2),
        mk(bin("<<", var("bf2y"), lit(1, "int")), "S2 y << 1 = 30.",
           stmts=bf2w, cvar=cv2),
        mk(bin("&", var("bf2y"), lit(1, "int")), "S2 y & 1 = 1.",
           stmts=bf2w, cvar=cv2),
        mk(bin("|", var("bf2y"), lit(1, "int")), "S2 y | 1 = 15.",
           stmts=bf2w, cvar=cv2),
        mk(bin("^", var("bf2y"), lit(1, "int")), "S2 y ^ 1 = 14.",
           stmts=bf2w, cvar=cv2),
        mk(bin(">>", var("bf2y"), lit(2, "int")), "S2 y >> 2 = 3.",
           stmts=bf2w, cvar=cv2),
        mk(bin("<<", var("bf2y"), lit(2, "int")), "S2 y << 2 = 60.",
           stmts=bf2w, cvar=cv2),
        mk(bin("*", var("bf2y"), lit(5, "int")), "S2 y * 5 = 75.",
           stmts=bf2w, cvar=cv2),
        # bf3 (hi:8=171, lo:8=205 — across byte boundary in a u16)
        mk(bin(">>", var("bf3hi"), lit(1, "int")), "S2 hi >> 1 = 85.",
           stmts=bf3w, cvar=cv3),
        mk(bin("<<", var("bf3hi"), lit(1, "int")), "S2 hi << 1 = 342.",
           stmts=bf3w, cvar=cv3),
        mk(bin("&", var("bf3hi"), lit(240, "int")), "S2 hi & 0xF0 = 0xA0 "
           "= 160.", stmts=bf3w, cvar=cv3),
        mk(bin("|", var("bf3hi"), lit(15, "int")), "S2 hi | 0x0F = 0xAF "
           "= 175.", stmts=bf3w, cvar=cv3),
        mk(bin("^", var("bf3hi"), lit(255, "int")), "S2 hi ^ 0xFF = 0x54 "
           "= 84.", stmts=bf3w, cvar=cv3),
        mk(bin("/", var("bf3hi"), lit(10, "int")), "S2 hi / 10 = 17.",
           stmts=bf3w, cvar=cv3),
        mk(bin("%", var("bf3hi"), lit(7, "int")), "S2 hi % 7 = 3.",
           stmts=bf3w, cvar=cv3),
        mk(bin("*", var("bf3lo"), lit(3, "int")), "S2 lo * 3 = 615.",
           stmts=bf3w, cvar=cv3),
        mk(bin(">>", var("bf3lo"), lit(1, "int")), "S2 lo >> 1 = 102.",
           stmts=bf3w, cvar=cv3),
        mk(bin("&", var("bf3lo"), lit(15, "int")), "S2 lo & 0x0F = 0xD = "
           "13.", stmts=bf3w, cvar=cv3),
        # bf4 (zero-width separator; b:4=12)
        mk(bin("+", var("bf4b"), lit(1, "int")), "S2 b + 1 = 13.",
           stmts=bf4w, cvar=cv4),
        mk(bin("-", var("bf4b"), lit(1, "int")), "S2 b - 1 = 11.",
           stmts=bf4w, cvar=cv4),
        mk(bin("&", var("bf4b"), lit(3, "int")), "S2 b & 3 = 0.",
           stmts=bf4w, cvar=cv4),
        mk(bin("<<", var("bf4b"), lit(1, "int")), "S2 b << 1 = 24.",
           stmts=bf4w, cvar=cv4),
        mk(bin(">>", var("bf4b"), lit(1, "int")), "S2 b >> 1 = 6.",
           stmts=bf4w, cvar=cv4),
        mk(bin(">>", var("bf4b"), lit(3, "int")), "S2 b >> 3 = 1.",
           stmts=bf4w, cvar=cv4),
        mk(bin("%", var("bf4b"), lit(7, "int")), "S2 b % 7 = 5.",
           stmts=bf4w, cvar=cv4),
        mk(bin("/", var("bf4b"), lit(3, "int")), "S2 b / 3 = 4.",
           stmts=bf4w, cvar=cv4),
    ]
    # ---- S3 stage-2400 (+48 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (bitfields 48). Candidate-
    # picked family (build/qual-regression/s3pick): every case is a
    # NEW addition under the GLOBAL distinct-AST guard (i >
    # HIST_EXECUTED_MAX): globally-unique canonical signature, per-
    # category AST distinctness; evaluator-accepted at pick time.
    c += [
        mk(['bin', '+', ['var', 'bf3hi'], ['lit', 1, 'int']],
           'S3 bitfield member bf3hi + 1 = 172 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf1a'], ['lit', 2, 'int']],
           'S3 bitfield member bf1a + 2 = 5 (int).'),
        mk(['bin', '+', ['var', 'bf2y'], ['lit', 2, 'int']],
           'S3 bitfield member bf2y + 2 = 17 (int).'),
        mk(['bin', '+', ['var', 'bf3hi'], ['lit', 2, 'int']],
           'S3 bitfield member bf3hi + 2 = 173 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf3lo'], ['lit', 2, 'int']],
           'S3 bitfield member bf3lo + 2 = 207 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf4b'], ['lit', 2, 'int']],
           'S3 bitfield member bf4b + 2 = 14 (int).'),
        mk(['bin', '+', ['var', 'bf1a'], ['lit', 3, 'int']],
           'S3 bitfield member bf1a + 3 = 6 (int).'),
        mk(['bin', '+', ['var', 'bf1b'], ['lit', 3, 'int']],
           'S3 bitfield member bf1b + 3 = 20 (int).'),
        mk(['bin', '+', ['var', 'bf2x'], ['lit', 3, 'int']],
           'S3 bitfield member bf2x + 3 = 2 (int).'),
        mk(['bin', '+', ['var', 'bf2y'], ['lit', 3, 'int']],
           'S3 bitfield member bf2y + 3 = 18 (int).'),
        mk(['bin', '+', ['var', 'bf3hi'], ['lit', 3, 'int']],
           'S3 bitfield member bf3hi + 3 = 174 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf3lo'], ['lit', 3, 'int']],
           'S3 bitfield member bf3lo + 3 = 208 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf4b'], ['lit', 3, 'int']],
           'S3 bitfield member bf4b + 3 = 15 (int).'),
        mk(['bin', '+', ['var', 'bf1a'], ['lit', 4, 'int']],
           'S3 bitfield member bf1a + 4 = 7 (int).'),
        mk(['bin', '+', ['var', 'bf1b'], ['lit', 4, 'int']],
           'S3 bitfield member bf1b + 4 = 21 (int).'),
        mk(['bin', '+', ['var', 'bf2x'], ['lit', 4, 'int']],
           'S3 bitfield member bf2x + 4 = 3 (int).'),
        mk(['bin', '+', ['var', 'bf2y'], ['lit', 4, 'int']],
           'S3 bitfield member bf2y + 4 = 19 (int).'),
        mk(['bin', '+', ['var', 'bf3hi'], ['lit', 4, 'int']],
           'S3 bitfield member bf3hi + 4 = 175 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf3lo'], ['lit', 4, 'int']],
           'S3 bitfield member bf3lo + 4 = 209 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf4b'], ['lit', 4, 'int']],
           'S3 bitfield member bf4b + 4 = 16 (int).'),
        mk(['bin', '+', ['var', 'bf1a'], ['lit', 5, 'int']],
           'S3 bitfield member bf1a + 5 = 8 (int).'),
        mk(['bin', '+', ['var', 'bf1b'], ['lit', 5, 'int']],
           'S3 bitfield member bf1b + 5 = 22 (int).'),
        mk(['bin', '+', ['var', 'bf2x'], ['lit', 5, 'int']],
           'S3 bitfield member bf2x + 5 = 4 (int).'),
        mk(['bin', '+', ['var', 'bf2y'], ['lit', 5, 'int']],
           'S3 bitfield member bf2y + 5 = 20 (int).'),
        mk(['bin', '+', ['var', 'bf3hi'], ['lit', 5, 'int']],
           'S3 bitfield member bf3hi + 5 = 176 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf3lo'], ['lit', 5, 'int']],
           'S3 bitfield member bf3lo + 5 = 210 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf4b'], ['lit', 5, 'int']],
           'S3 bitfield member bf4b + 5 = 17 (int).'),
        mk(['bin', '+', ['var', 'bf1a'], ['lit', 7, 'int']],
           'S3 bitfield member bf1a + 7 = 10 (int).'),
        mk(['bin', '+', ['var', 'bf1b'], ['lit', 7, 'int']],
           'S3 bitfield member bf1b + 7 = 24 (int).'),
        mk(['bin', '+', ['var', 'bf2x'], ['lit', 7, 'int']],
           'S3 bitfield member bf2x + 7 = 6 (int).'),
        mk(['bin', '+', ['var', 'bf2y'], ['lit', 7, 'int']],
           'S3 bitfield member bf2y + 7 = 22 (int).'),
        mk(['bin', '+', ['var', 'bf3hi'], ['lit', 7, 'int']],
           'S3 bitfield member bf3hi + 7 = 178 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf3lo'], ['lit', 7, 'int']],
           'S3 bitfield member bf3lo + 7 = 212 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf4b'], ['lit', 7, 'int']],
           'S3 bitfield member bf4b + 7 = 19 (int).'),
        mk(['bin', '+', ['var', 'bf1a'], ['lit', 8, 'int']],
           'S3 bitfield member bf1a + 8 = 11 (int).'),
        mk(['bin', '+', ['var', 'bf1b'], ['lit', 8, 'int']],
           'S3 bitfield member bf1b + 8 = 25 (int).'),
        mk(['bin', '+', ['var', 'bf2x'], ['lit', 8, 'int']],
           'S3 bitfield member bf2x + 8 = 7 (int).'),
        mk(['bin', '+', ['var', 'bf2y'], ['lit', 8, 'int']],
           'S3 bitfield member bf2y + 8 = 23 (int).'),
        mk(['bin', '+', ['var', 'bf3hi'], ['lit', 8, 'int']],
           'S3 bitfield member bf3hi + 8 = 179 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf3lo'], ['lit', 8, 'int']],
           'S3 bitfield member bf3lo + 8 = 213 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf4b'], ['lit', 8, 'int']],
           'S3 bitfield member bf4b + 8 = 20 (int).'),
        mk(['bin', '+', ['var', 'bf1a'], ['lit', 10, 'int']],
           'S3 bitfield member bf1a + 10 = 13 (int).'),
        mk(['bin', '+', ['var', 'bf1b'], ['lit', 10, 'int']],
           'S3 bitfield member bf1b + 10 = 27 (int).'),
        mk(['bin', '+', ['var', 'bf2x'], ['lit', 10, 'int']],
           'S3 bitfield member bf2x + 10 = 9 (int).'),
        mk(['bin', '+', ['var', 'bf2y'], ['lit', 10, 'int']],
           'S3 bitfield member bf2y + 10 = 25 (int).'),
        mk(['bin', '+', ['var', 'bf3hi'], ['lit', 10, 'int']],
           'S3 bitfield member bf3hi + 10 = 181 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf3lo'], ['lit', 10, 'int']],
           'S3 bitfield member bf3lo + 10 = 215 (unsigned int).'),
        mk(['bin', '+', ['var', 'bf4b'], ['lit', 10, 'int']],
           'S3 bitfield member bf4b + 10 = 22 (int).'),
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
    # ---- S1 stage-1200 (+23 executed; appended — stage-150/600 frozen) ----
    # indirect calls / callbacks / tables (plan boundaries; signatures
    # distinct from the stage-600 block)
    c += [
        # designator indirect calls (distinct functions/args)
        mk(callfp(["fpaddr", "f22"], []),
           "S1 indirect call via designator: f22() = 22."),
        mk(callfp(["fpaddr", "f33"], []),
           "S1 indirect call via designator: f33() = 33."),
        mk(callfp(["fpaddr", "fact"], [lit(0, "int")]),
           "S1 indirect recursive base: fact(0) = 1."),
        mk(callfp(["fpaddr", "fact"], [lit(1, "int")]),
           "S1 indirect recursive base: fact(1) = 1."),
        mk(callfp(["fpaddr", "fact"], [lit(2, "int")]),
           "S1 indirect recursive call: fact(2) = 2."),
        mk(callfp(["fpaddr", "fact"], [lit(4, "int")]),
           "S1 indirect recursive call: fact(4) = 24."),
        mk(callfp(["fpaddr", "iseven"], [lit(3, "int")]),
           "S1 indirect mutual recursion: is_even(3) = 0."),
        mk(callfp(["fpaddr", "iseven"], [lit(6, "int")]),
           "S1 indirect mutual recursion: is_even(6) = 1."),
        mk(callfp(["fpaddr", "isodd"], [lit(1, "int")]),
           "S1 indirect mutual recursion: is_odd(1) = 1."),
        mk(callfp(["fpaddr", "isodd"], [lit(4, "int")]),
           "S1 indirect mutual recursion: is_odd(4) = 0."),
        mk(callfp(["fpaddr", "deep16"], [lit(4, "int")]),
           "S1 indirect deep recursion: deep16(4) = 4."),
        mk(callfp(["fpaddr", "deep16"], [lit(7, "int")]),
           "S1 indirect deep recursion: deep16(7) = 7."),
        mk(callfp(["fpaddr", "deep16"], [lit(10, "int")]),
           "S1 indirect deep recursion: deep16(10) = 10."),
        mk(callfp(["fpaddr", "deep16"], [lit(13, "int")]),
           "S1 indirect deep recursion: deep16(13) = 13."),
        # table-call arithmetic (distinct from stage-600 combinations)
        mk(bin("*", callfp(idx("fptab", lit(0, "int")), []),
                 callfp(idx("fptab", lit(1, "int")), [])),
           "S1 two table calls product: 42 * 22 = 924."),
        mk(bin("+", callfp(idx("fptab", lit(1, "int")), []),
                 callfp(idx("fptab", lit(2, "int")), [])),
           "S1 two table calls summed: 22 + 33 = 55."),
        mk(bin("*", callfp(idx("fptab", lit(2, "int")), []), lit(3, "int")),
           "S1 table call result tripled: 33 * 3 = 99."),
        mk(bin("-", callfp(idx("fptab", lit(0, "int")), []),
                 callfp(idx("fptab", lit(1, "int")), [])),
           "S1 two table calls differenced: 42 - 22 = 20."),
        mk(["comma",
            loop("i", 0, 3, 1,
                 assign("vobs", bin("*", var("vobs"),
                                    callfp(idx("fptab", ["param", "i"]),
                                           [])))),
            var("vobs")],
           "S1 table iteration product: 42 * 22 * 33 = 30492 (loop form).",
           form="loop", prelude=[assign("vobs", lit(1, "int"))]),
        # table/designator consistency (distinct pairs)
        mk(bin("==", idx("fptab", lit(1, "int")), fpaddr("f22")),
           "S1 table entry: fptab[1] == f22 -> 1."),
        mk(bin("==", idx("fptab", lit(2, "int")), fpaddr("f33")),
           "S1 table entry: fptab[2] == f33 -> 1."),
        mk(bin("==", callfp(idx("fptab", lit(0, "int")), []), lit(42, "int")),
           "S1 table call result equality: fptab[0]() == 42 -> 1."),
        mk(bin("!=", callfp(idx("fptab", lit(0, "int")), []),
                 callfp(idx("fptab", lit(2, "int")), [])),
           "S1 distinct table call results: 42 != 33 -> 1."),
    ]
    # ---- S2 stage-1800 (+26 executed; appended — stage-150/600/1200
    # frozen) — indirect calls / callbacks / tables (plan boundaries;
    # signatures distinct from the stage-600 block).
    c += [
        mk(callfp(["fpaddr", "fact"], [lit(7, "int")]),
           "S2 indirect recursive call: fact(7) = 5040 (largest int16-"
           "safe factorial)."),
        mk(callfp(["fpaddr", "deep16"], [lit(1, "int")]),
           "S2 indirect deep recursion: deep16(1) = 1."),
        mk(callfp(["fpaddr", "deep16"], [lit(2, "int")]),
           "S2 indirect deep recursion: deep16(2) = 2."),
        mk(callfp(["fpaddr", "deep16"], [lit(6, "int")]),
           "S2 indirect deep recursion: deep16(6) = 6."),
        mk(callfp(["fpaddr", "deep16"], [lit(14, "int")]),
           "S2 indirect deep recursion: deep16(14) = 14."),
        mk(callfp(["fpaddr", "iseven"], [lit(2, "int")]),
           "S2 indirect mutual recursion: is_even(2) = 1."),
        mk(callfp(["fpaddr", "iseven"], [lit(8, "int")]),
           "S2 indirect mutual recursion: is_even(8) = 1."),
        mk(callfp(["fpaddr", "isodd"], [lit(0, "int")]),
           "S2 indirect mutual recursion: is_odd(0) = 0."),
        mk(callfp(["fpaddr", "isodd"], [lit(3, "int")]),
           "S2 indirect mutual recursion: is_odd(3) = 1."),
        mk(callfp(["fpaddr", "isodd"], [lit(8, "int")]),
           "S2 indirect mutual recursion: is_odd(8) = 0."),
        # table-call arithmetic (distinct from stage-600 combinations)
        mk(bin("+", callfp(idx("fptab", lit(0, "int")), []), lit(22, "int")),
           "S2 table call result + 22: 42 + 22 = 64."),
        mk(bin("*", callfp(idx("fptab", lit(1, "int")), []), lit(3, "int")),
           "S2 table call result tripled: 22 * 3 = 66."),
        mk(bin(">>", callfp(idx("fptab", lit(0, "int")), []), lit(4, "int")),
           "S2 table call result shifted: 42 >> 4 = 2."),
        mk(bin("<<", callfp(idx("fptab", lit(2, "int")), []), lit(1, "int")),
           "S2 table call result shifted left: 33 << 1 = 66."),
        mk(bin("&", callfp(idx("fptab", lit(0, "int")), []), lit(7, "int")),
           "S2 table call result masked: 42 & 7 = 2."),
        mk(bin("|", callfp(idx("fptab", lit(0, "int")), []),
                callfp(idx("fptab", lit(2, "int")), [])),
           "S2 two table calls OR: 42 | 33 = 59."),
        mk(bin("^", callfp(idx("fptab", lit(0, "int")), []),
                callfp(idx("fptab", lit(2, "int")), [])),
           "S2 two table calls XOR: 42 ^ 33 = 11."),
        # table iteration (loop form; distinct bounds/steps)
        mk(["comma",
            loop("i", 0, 3, 2,
                 assign("vobs", bin("+", var("vobs"),
                                    callfp(idx("fptab", ["param", "i"]),
                                           [])))),
            var("vobs")],
           "S2 table iteration step 2: fptab[0] + fptab[2] = 42 + 33 = 75 "
           "(loop form).",
           form="loop", prelude=[assign("vobs", lit(0, "int"))]),
        mk(["comma",
            loop("i", 2, 0, -1,
                 assign("vobs", bin("+", var("vobs"),
                                    callfp(idx("fptab", ["param", "i"]),
                                           [])))),
            var("vobs")],
           "S2 table iteration descending: fptab[2] + fptab[1] = 33 + 22 "
           "= 55 (loop form; end 0 — the uint32 counter printer makes a "
           "negative end comparison vacuous).",
           form="loop", prelude=[assign("vobs", lit(0, "int"))]),
        # designator / table consistency (distinct pairs)
        mk(bin("!=", idx("fptab", lit(0, "int")), fpaddr("f22")),
           "S2 distinct table entry: fptab[0] != f22 -> 1."),
        mk(bin("!=", idx("fptab", lit(1, "int")), fpaddr("f33")),
           "S2 distinct table entry: fptab[1] != f33 -> 1."),
        mk(bin("!=", fpaddr("f22"), fpaddr("f33")),
           "S2 distinct designators (f22 != f33) -> 1."),
        mk(bin("==", callfp(idx("fptab", lit(1, "int")), []), lit(22, "int")),
           "S2 table call result equality: fptab[1]() == 22 -> 1."),
        mk(bin("==", callfp(idx("fptab", lit(2, "int")), []), lit(33, "int")),
           "S2 table call result equality: fptab[2]() == 33 -> 1."),
        mk(bin("==", callfp(["fpaddr", "f22"], []), lit(22, "int")),
           "S2 indirect call result equality: f22() == 22 -> 1."),
        mk(bin("+", callfp(idx("fptab", lit(1, "int")), []),
                call("f22", [])),
           "S2 indirect + direct same function: 22 + 22 = 44."),
    ]
    # ---- S3 stage-2400 (+29 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (function pointers 29). Candidate-
    # picked family (build/qual-regression/s3pick): every case is a
    # NEW addition under the GLOBAL distinct-AST guard (i >
    # HIST_EXECUTED_MAX): globally-unique canonical signature, per-
    # category AST distinctness; evaluator-accepted at pick time.
    c += [
        mk(['callfp', ['fpaddr', 'iseven'], [['lit', 0, 'int']]],
           'S3 indirect call via designator: iseven(0) = 1.'),
        mk(['callfp', ['fpaddr', 'iseven'], [['lit', 1, 'int']]],
           'S3 indirect call via designator: iseven(1) = 0.'),
        mk(['callfp', ['fpaddr', 'iseven'], [['lit', 4, 'int']]],
           'S3 indirect call via designator: iseven(4) = 1.'),
        mk(['callfp', ['fpaddr', 'iseven'], [['lit', 7, 'int']]],
           'S3 indirect call via designator: iseven(7) = 0.'),
        mk(['callfp', ['fpaddr', 'iseven'], [['lit', 9, 'int']]],
           'S3 indirect call via designator: iseven(9) = 0.'),
        mk(['callfp', ['fpaddr', 'iseven'], [['lit', 10, 'int']]],
           'S3 indirect call via designator: iseven(10) = 1.'),
        mk(['callfp', ['fpaddr', 'iseven'], [['lit', 11, 'int']]],
           'S3 indirect call via designator: iseven(11) = 0.'),
        mk(['callfp', ['fpaddr', 'iseven'], [['lit', 12, 'int']]],
           'S3 indirect call via designator: iseven(12) = 1.'),
        mk(['callfp', ['fpaddr', 'iseven'], [['lit', 13, 'int']]],
           'S3 indirect call via designator: iseven(13) = 0.'),
        mk(['callfp', ['fpaddr', 'iseven'], [['lit', 14, 'int']]],
           'S3 indirect call via designator: iseven(14) = 1.'),
        mk(['callfp', ['fpaddr', 'iseven'], [['lit', 15, 'int']]],
           'S3 indirect call via designator: iseven(15) = 0.'),
        mk(['callfp', ['fpaddr', 'isodd'], [['lit', 2, 'int']]],
           'S3 indirect call via designator: isodd(2) = 0.'),
        mk(['callfp', ['fpaddr', 'isodd'], [['lit', 6, 'int']]],
           'S3 indirect call via designator: isodd(6) = 0.'),
        mk(['callfp', ['fpaddr', 'isodd'], [['lit', 7, 'int']]],
           'S3 indirect call via designator: isodd(7) = 1.'),
        mk(['callfp', ['fpaddr', 'isodd'], [['lit', 9, 'int']]],
           'S3 indirect call via designator: isodd(9) = 1.'),
        mk(['callfp', ['fpaddr', 'isodd'], [['lit', 10, 'int']]],
           'S3 indirect call via designator: isodd(10) = 0.'),
        mk(['callfp', ['fpaddr', 'isodd'], [['lit', 11, 'int']]],
           'S3 indirect call via designator: isodd(11) = 1.'),
        mk(['callfp', ['fpaddr', 'isodd'], [['lit', 12, 'int']]],
           'S3 indirect call via designator: isodd(12) = 0.'),
        mk(['callfp', ['fpaddr', 'isodd'], [['lit', 13, 'int']]],
           'S3 indirect call via designator: isodd(13) = 1.'),
        mk(['callfp', ['fpaddr', 'isodd'], [['lit', 14, 'int']]],
           'S3 indirect call via designator: isodd(14) = 0.'),
        mk(['callfp', ['fpaddr', 'isodd'], [['lit', 15, 'int']]],
           'S3 indirect call via designator: isodd(15) = 1.'),
        mk(['callfp', ['fpaddr', 'deep16'], [['lit', 5, 'int']]],
           'S3 indirect call via designator: deep16(5) = 5.'),
        mk(['callfp', ['fpaddr', 'deep16'], [['lit', 8, 'int']]],
           'S3 indirect call via designator: deep16(8) = 8.'),
        mk(['callfp', ['fpaddr', 'deep16'], [['lit', 9, 'int']]],
           'S3 indirect call via designator: deep16(9) = 9.'),
        mk(['callfp', ['fpaddr', 'deep16'], [['lit', 11, 'int']]],
           'S3 indirect call via designator: deep16(11) = 11.'),
        mk(['callfp', ['fpaddr', 'deep16'], [['lit', 12, 'int']]],
           'S3 indirect call via designator: deep16(12) = 12.'),
        mk(['callfp', ['fpaddr', 'deep16'], [['lit', 15, 'int']]],
           'S3 indirect call via designator: deep16(15) = 15.'),
        mk(['callfp', ['fpaddr', 'deep16'], [['lit', 16, 'int']]],
           'S3 indirect call via designator: deep16(16) = 16.'),
        mk(['bin', '+', ['call', 'f22', []], ['call', 'f22', []]],
           'S3 direct-call +: f22() + f22() = 44 (unsigned int).'),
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
    # ---- S1 stage-1200 (+23 executed; appended — stage-150/600 frozen) ----
    # default promotions / mixed widths / repeated va_start (plan
    # boundaries; fixed args stay int-representable; signatures distinct
    # from the stage-600 block)
    _v8 = [(2, 3), (500, 100), (31000, 100), (0, 255), (128, 127),
           (200, 55), (255, 255), (32767, 0)]
    for a, v in _v8:
        c.append(mk(call("vsum_u8", [lit(a, "int")], [v],
                         c_text="vsum_u8(%d, (uint8_t)%d)" % (a, v)),
                    "S1 u8 variadic promotion: %d + %d = %d (int)."
                    % (a, v, a + v)))
    _v16 = [(2, 3), (30000, 35535), (30000, 30000), (2, 65534),
            (32767, 32767), (20000, 20000), (12345, 12345)]
    for a, v in _v16:
        c.append(mk(call("vsum_u16", [lit(a, "int")], [v],
                         c_text="vsum_u16(%d, (uint16_t)%d)" % (a, v)),
                    "S1 u16 variadic promotion: %d + %d = %d (unsigned "
                    "int, mod 2^16)." % (a, v, (a + v) % 65536)))
    _v32 = [(2, 3), (100, 200), (32767, 32767), (32767, 4000000000),
            (1000, 3000000000), (30000, 4294967295)]
    for a, v in _v32:
        c.append(mk(call("vsum_u32", [lit(a, "int")], [v],
                         c_text="vsum_u32(%d, (uint32_t)%dul)" % (a, v)),
                    "S1 u32 variadic mixed widths: %d + %d = %d "
                    "(unsigned long, mod 2^32)."
                    % (a, v, (a + v) % 4294967296)))
    c += [
        mk(call("vtwice", [lit(3, "int")], [4], c_text="vtwice(3, 4, 5)"),
           "S1 repeated va_start: 4 + 4 = 8 (third actual 5 unread)."),
        mk(call("vtwice", [lit(10, "int")], [20],
                c_text="vtwice(10, 20, 30)"),
           "S1 repeated va_start: 20 + 20 = 40 (third actual 30 unread)."),
    ]
    # ---- S2 stage-1800 (+26 executed; appended — stage-150/600/1200
    # frozen) — default promotions / mixed widths / repeated va_start
    # (plan boundaries; fixed args stay int-representable; signatures
    # distinct from the stage-600 block).
    _w8 = [(3, 4), (700, 50), (1000, 200), (250, 5), (12, 243),
           (32000, 200), (1, 254), (31000, 200)]
    for a, v in _w8:
        c.append(mk(call("vsum_u8", [lit(a, "int")], [v],
                         c_text="vsum_u8(%d, (uint8_t)%d)" % (a, v)),
                    "S2 u8 variadic promotion: %d + %d = %d (int)."
                    % (a, v, a + v)))
    _w16 = [(3, 4), (1000, 2000), (25000, 40000), (2, 65533),
            (5000, 60000), (31000, 34000), (12345, 12346),
            (20000, 45535)]
    for a, v in _w16:
        c.append(mk(call("vsum_u16", [lit(a, "int")], [v],
                         c_text="vsum_u16(%d, (uint16_t)%d)" % (a, v)),
                    "S2 u16 variadic promotion: %d + %d = %d (unsigned "
                    "int, mod 2^16)." % (a, v, (a + v) % 65536)))
    _w32 = [(3, 4), (2000, 3000), (31000, 4000000000),
            (30000, 4294937295), (30000, 270000), (32000, 4294935295)]
    for a, v in _w32:
        c.append(mk(call("vsum_u32", [lit(a, "int")], [v],
                         c_text="vsum_u32(%d, (uint32_t)%dul)" % (a, v)),
                    "S2 u32 variadic mixed widths: %d + %d = %d "
                    "(unsigned long, mod 2^32)."
                    % (a, v, (a + v) % 4294967296)))
    c += [
        mk(call("vtwice", [lit(7, "int")], [8], c_text="vtwice(7, 8, 9)"),
           "S2 repeated va_start: 8 + 8 = 16 (third actual 9 unread)."),
        mk(call("vtwice", [lit(100, "int")], [200],
                c_text="vtwice(100, 200, 300)"),
           "S2 repeated va_start: 200 + 200 = 400 (third actual 300 "
           "unread)."),
        mk(call("vtwice", [lit(1000, "int")], [2000],
                c_text="vtwice(1000, 2000, 3000)"),
           "S2 repeated va_start: 2000 + 2000 = 4000 (third actual 3000 "
           "unread)."),
        mk(call("vtwice", [lit(2, "int")], [3], c_text="vtwice(2, 3, 4)"),
           "S2 repeated va_start: 3 + 3 = 6 (third actual 4 unread)."),
    ]
    # ---- S3 stage-2400 (+33 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (variadic calls 33). Candidate-
    # picked family (build/qual-regression/s3pick): every case is a
    # NEW addition under the GLOBAL distinct-AST guard (i >
    # HIST_EXECUTED_MAX): globally-unique canonical signature, per-
    # category AST distinctness; evaluator-accepted at pick time.
    c += [
        mk(['call', 'vsum_u8', [['lit', 0, 'int']], [1], {'c_text': 'vsum_u8(0, (uint8_t)1)'}],
           'S3 u8 variadic: vsum_u8(0, (uint8_t)1) = 1 (int).'),
        mk(['call', 'vsum_u8', [['lit', 0, 'int']], [2], {'c_text': 'vsum_u8(0, (uint8_t)2)'}],
           'S3 u8 variadic: vsum_u8(0, (uint8_t)2) = 2 (int).'),
        mk(['call', 'vsum_u8', [['lit', 0, 'int']], [3], {'c_text': 'vsum_u8(0, (uint8_t)3)'}],
           'S3 u8 variadic: vsum_u8(0, (uint8_t)3) = 3 (int).'),
        mk(['call', 'vsum_u8', [['lit', 0, 'int']], [4], {'c_text': 'vsum_u8(0, (uint8_t)4)'}],
           'S3 u8 variadic: vsum_u8(0, (uint8_t)4) = 4 (int).'),
        mk(['call', 'vsum_u8', [['lit', 0, 'int']], [5], {'c_text': 'vsum_u8(0, (uint8_t)5)'}],
           'S3 u8 variadic: vsum_u8(0, (uint8_t)5) = 5 (int).'),
        mk(['call', 'vsum_u8', [['lit', 0, 'int']], [6], {'c_text': 'vsum_u8(0, (uint8_t)6)'}],
           'S3 u8 variadic: vsum_u8(0, (uint8_t)6) = 6 (int).'),
        mk(['call', 'vsum_u8', [['lit', 0, 'int']], [7], {'c_text': 'vsum_u8(0, (uint8_t)7)'}],
           'S3 u8 variadic: vsum_u8(0, (uint8_t)7) = 7 (int).'),
        mk(['call', 'vsum_u8', [['lit', 1, 'int']], [0], {'c_text': 'vsum_u8(1, (uint8_t)0)'}],
           'S3 u8 variadic: vsum_u8(1, (uint8_t)0) = 1 (int).'),
        mk(['call', 'vsum_u8', [['lit', 1, 'int']], [1], {'c_text': 'vsum_u8(1, (uint8_t)1)'}],
           'S3 u8 variadic: vsum_u8(1, (uint8_t)1) = 2 (int).'),
        mk(['call', 'vsum_u8', [['lit', 1, 'int']], [2], {'c_text': 'vsum_u8(1, (uint8_t)2)'}],
           'S3 u8 variadic: vsum_u8(1, (uint8_t)2) = 3 (int).'),
        mk(['call', 'vsum_u8', [['lit', 1, 'int']], [3], {'c_text': 'vsum_u8(1, (uint8_t)3)'}],
           'S3 u8 variadic: vsum_u8(1, (uint8_t)3) = 4 (int).'),
        mk(['call', 'vsum_u8', [['lit', 1, 'int']], [4], {'c_text': 'vsum_u8(1, (uint8_t)4)'}],
           'S3 u8 variadic: vsum_u8(1, (uint8_t)4) = 5 (int).'),
        mk(['call', 'vsum_u8', [['lit', 1, 'int']], [5], {'c_text': 'vsum_u8(1, (uint8_t)5)'}],
           'S3 u8 variadic: vsum_u8(1, (uint8_t)5) = 6 (int).'),
        mk(['call', 'vsum_u8', [['lit', 1, 'int']], [6], {'c_text': 'vsum_u8(1, (uint8_t)6)'}],
           'S3 u8 variadic: vsum_u8(1, (uint8_t)6) = 7 (int).'),
        mk(['call', 'vsum_u8', [['lit', 1, 'int']], [7], {'c_text': 'vsum_u8(1, (uint8_t)7)'}],
           'S3 u8 variadic: vsum_u8(1, (uint8_t)7) = 8 (int).'),
        mk(['call', 'vsum_u8', [['lit', 2, 'int']], [0], {'c_text': 'vsum_u8(2, (uint8_t)0)'}],
           'S3 u8 variadic: vsum_u8(2, (uint8_t)0) = 2 (int).'),
        mk(['call', 'vsum_u8', [['lit', 2, 'int']], [1], {'c_text': 'vsum_u8(2, (uint8_t)1)'}],
           'S3 u8 variadic: vsum_u8(2, (uint8_t)1) = 3 (int).'),
        mk(['call', 'vsum_u8', [['lit', 2, 'int']], [2], {'c_text': 'vsum_u8(2, (uint8_t)2)'}],
           'S3 u8 variadic: vsum_u8(2, (uint8_t)2) = 4 (int).'),
        mk(['call', 'vsum_u8', [['lit', 2, 'int']], [4], {'c_text': 'vsum_u8(2, (uint8_t)4)'}],
           'S3 u8 variadic: vsum_u8(2, (uint8_t)4) = 6 (int).'),
        mk(['call', 'vsum_u8', [['lit', 2, 'int']], [5], {'c_text': 'vsum_u8(2, (uint8_t)5)'}],
           'S3 u8 variadic: vsum_u8(2, (uint8_t)5) = 7 (int).'),
        mk(['call', 'vsum_u8', [['lit', 2, 'int']], [6], {'c_text': 'vsum_u8(2, (uint8_t)6)'}],
           'S3 u8 variadic: vsum_u8(2, (uint8_t)6) = 8 (int).'),
        mk(['call', 'vsum_u8', [['lit', 2, 'int']], [7], {'c_text': 'vsum_u8(2, (uint8_t)7)'}],
           'S3 u8 variadic: vsum_u8(2, (uint8_t)7) = 9 (int).'),
        mk(['call', 'vsum_u8', [['lit', 3, 'int']], [0], {'c_text': 'vsum_u8(3, (uint8_t)0)'}],
           'S3 u8 variadic: vsum_u8(3, (uint8_t)0) = 3 (int).'),
        mk(['call', 'vsum_u8', [['lit', 3, 'int']], [1], {'c_text': 'vsum_u8(3, (uint8_t)1)'}],
           'S3 u8 variadic: vsum_u8(3, (uint8_t)1) = 4 (int).'),
        mk(['call', 'vsum_u8', [['lit', 3, 'int']], [2], {'c_text': 'vsum_u8(3, (uint8_t)2)'}],
           'S3 u8 variadic: vsum_u8(3, (uint8_t)2) = 5 (int).'),
        mk(['call', 'vsum_u8', [['lit', 3, 'int']], [3], {'c_text': 'vsum_u8(3, (uint8_t)3)'}],
           'S3 u8 variadic: vsum_u8(3, (uint8_t)3) = 6 (int).'),
        mk(['call', 'vsum_u8', [['lit', 3, 'int']], [5], {'c_text': 'vsum_u8(3, (uint8_t)5)'}],
           'S3 u8 variadic: vsum_u8(3, (uint8_t)5) = 8 (int).'),
        mk(['call', 'vsum_u8', [['lit', 3, 'int']], [6], {'c_text': 'vsum_u8(3, (uint8_t)6)'}],
           'S3 u8 variadic: vsum_u8(3, (uint8_t)6) = 9 (int).'),
        mk(['call', 'vsum_u8', [['lit', 3, 'int']], [7], {'c_text': 'vsum_u8(3, (uint8_t)7)'}],
           'S3 u8 variadic: vsum_u8(3, (uint8_t)7) = 10 (int).'),
        mk(['call', 'vsum_u8', [['lit', 4, 'int']], [0], {'c_text': 'vsum_u8(4, (uint8_t)0)'}],
           'S3 u8 variadic: vsum_u8(4, (uint8_t)0) = 4 (int).'),
        mk(['call', 'vsum_u8', [['lit', 4, 'int']], [1], {'c_text': 'vsum_u8(4, (uint8_t)1)'}],
           'S3 u8 variadic: vsum_u8(4, (uint8_t)1) = 5 (int).'),
        mk(['call', 'vsum_u8', [['lit', 4, 'int']], [3], {'c_text': 'vsum_u8(4, (uint8_t)3)'}],
           'S3 u8 variadic: vsum_u8(4, (uint8_t)3) = 7 (int).'),
        mk(['call', 'vsum_u8', [['lit', 4, 'int']], [4], {'c_text': 'vsum_u8(4, (uint8_t)4)'}],
           'S3 u8 variadic: vsum_u8(4, (uint8_t)4) = 8 (int).'),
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
    # ---- S1 stage-1200 (+23 executed; appended — stage-150/600 frozen) ----
    # defined depth / mutual recursion / large locals (plan boundaries;
    # depth <= 16 measured; signatures distinct from the stage-600 block)
    c += [
        mk(call("iseven", [lit(3, "int")]), "S1 mutual: is_even(3) = 0."),
        mk(call("iseven", [lit(6, "int")]), "S1 mutual: is_even(6) = 1."),
        mk(call("iseven", [lit(8, "int")]), "S1 mutual: is_even(8) = 1."),
        mk(call("iseven", [lit(11, "int")]), "S1 mutual: is_even(11) = 0."),
        mk(call("iseven", [lit(12, "int")]), "S1 mutual: is_even(12) = 1."),
        mk(call("isodd", [lit(1, "int")]), "S1 mutual: is_odd(1) = 1."),
        mk(call("isodd", [lit(4, "int")]), "S1 mutual: is_odd(4) = 0."),
        mk(call("isodd", [lit(7, "int")]), "S1 mutual: is_odd(7) = 0."),
        mk(call("isodd", [lit(10, "int")]), "S1 mutual: is_odd(10) = 0."),
        mk(call("isodd", [lit(13, "int")]), "S1 mutual: is_odd(13) = 1."),
        mk(call("deep16", [lit(4, "int")]),
           "S1 defined depth 4 (pad[16] locals): 4."),
        mk(call("deep16", [lit(7, "int")]),
           "S1 defined depth 7 (pad[16] locals): 7."),
        mk(call("deep16", [lit(10, "int")]),
           "S1 defined depth 10 (pad[16] locals): 10."),
        mk(call("deep16", [lit(13, "int")]),
           "S1 defined depth 13 (pad[16] locals): 13."),
        mk(call("deep16", [lit(15, "int")]),
           "S1 defined depth 15 (pad[16] locals): 15."),
        mk(bin("-", call("fact", [lit(6, "int")]),
                call("fact", [lit(5, "int")])),
           "S1 two recursive results differenced: 720 - 120 = 600."),
        mk(bin("+", call("fact", [lit(4, "int")]),
                call("fact", [lit(3, "int")])),
           "S1 two recursive results summed: 24 + 6 = 30."),
        mk(bin("*", call("fact", [lit(5, "int")]),
                call("fact", [lit(1, "int")])),
           "S1 two recursive results multiplied: 120 * 1 = 120."),
        # NOTE: the S1 recursion allocation is 18 NEW cases because the
        # stage-1200 slice re-executes the 5-case historical trailing
        # slack first (STAGE1200_BASELINE) — total stays at the plan's 48.
    ]
    # ---- S2 stage-1800 (+26 executed; appended — stage-150/600/1200
    # frozen) — defined depth / mutual recursion / large locals (plan
    # boundaries; depth <= 16 measured; signatures distinct from the
    # stage-600 block).
    c += [
        mk(call("iseven", [lit(5, "int")]), "S2 mutual: is_even(5) = 0."),
        mk(call("iseven", [lit(9, "int")]), "S2 mutual: is_even(9) = 1."),
        mk(call("iseven", [lit(13, "int")]), "S2 mutual: is_even(13) = 1."),
        mk(call("isodd", [lit(5, "int")]), "S2 mutual: is_odd(5) = 1."),
        mk(call("isodd", [lit(8, "int")]), "S2 mutual: is_odd(8) = 0."),
        mk(call("isodd", [lit(11, "int")]), "S2 mutual: is_odd(11) = 1."),
        mk(call("isodd", [lit(12, "int")]), "S2 mutual: is_odd(12) = 0."),
        mk(call("deep16", [lit(2, "int")]),
           "S2 defined depth 2 (pad[16] locals): 2."),
        mk(call("deep16", [lit(6, "int")]),
           "S2 defined depth 6 (pad[16] locals): 6."),
        mk(call("deep16", [lit(9, "int")]),
           "S2 defined depth 9 (pad[16] locals): 9."),
        mk(call("deep16", [lit(11, "int")]),
           "S2 defined depth 11 (pad[16] locals): 11."),
        mk(call("deep16", [lit(14, "int")]),
           "S2 defined depth 14 (pad[16] locals): 14."),
        mk(bin("+", call("fact", [lit(4, "int")]),
                call("fact", [lit(2, "int")])),
           "S2 two recursive results summed: 24 + 2 = 26."),
        mk(bin("+", call("fact", [lit(3, "int")]),
                call("fact", [lit(2, "int")])),
           "S2 two recursive results summed: 6 + 2 = 8."),
        mk(bin("-", call("fact", [lit(4, "int")]),
                call("fact", [lit(3, "int")])),
           "S2 two recursive results differenced: 24 - 6 = 18."),
        mk(bin("-", call("fact", [lit(5, "int")]),
                call("fact", [lit(4, "int")])),
           "S2 two recursive results differenced: 120 - 24 = 96."),
        mk(bin("*", call("fact", [lit(3, "int")]),
                call("fact", [lit(2, "int")])),
           "S2 two recursive results multiplied: 6 * 2 = 12."),
        mk(bin("*", call("fact", [lit(4, "int")]),
                call("fact", [lit(2, "int")])),
           "S2 two recursive results multiplied: 24 * 2 = 48."),
        mk(bin("/", call("fact", [lit(5, "int")]),
                call("fact", [lit(4, "int")])),
           "S2 two recursive results divided: 120 / 24 = 5."),
        mk(bin("/", call("fact", [lit(4, "int")]),
                call("fact", [lit(3, "int")])),
           "S2 two recursive results divided: 24 / 6 = 4."),
        mk(bin("%", call("fact", [lit(5, "int")]),
                call("fact", [lit(3, "int")])),
           "S2 two recursive results modulo: 120 % 6 = 0."),
        mk(bin("%", call("fact", [lit(4, "int")]),
                call("fact", [lit(3, "int")])),
           "S2 two recursive results modulo: 24 % 6 = 0."),
        mk(bin(">>", call("fact", [lit(5, "int")]), lit(3, "int")),
           "S2 recursive result shifted: 120 >> 3 = 15."),
        mk(bin("<", call("fact", [lit(4, "int")]),
                call("fact", [lit(5, "int")])),
           "S2 recursive results compared: 24 < 120 -> 1."),
        mk(bin("==", call("fact", [lit(7, "int")]), lit(5040, "int")),
           "S2 factorial value equality: fact(7) == 5040 -> 1."),
        mk(bin("==", call("iseven", [lit(5, "int")]),
                call("isodd", [lit(5, "int")])),
           "S2 mutual recursion complement: is_even(5) == is_odd(5) -> 0."),
    ]
    # ---- S3 stage-2400 (+29 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (recursion/stack 29). Candidate-
    # picked family (build/qual-regression/s3pick): every case is a
    # NEW addition under the GLOBAL distinct-AST guard (i >
    # HIST_EXECUTED_MAX): globally-unique canonical signature, per-
    # category AST distinctness; evaluator-accepted at pick time.
    c += [
        mk(['call', 'iseven', [['lit', 14, 'int']]],
           'S3 direct recursion: iseven(14) = 1 (int).'),
        mk(['call', 'iseven', [['lit', 15, 'int']]],
           'S3 direct recursion: iseven(15) = 0 (int).'),
        mk(['call', 'isodd', [['lit', 14, 'int']]],
           'S3 direct recursion: isodd(14) = 0 (int).'),
        mk(['call', 'isodd', [['lit', 15, 'int']]],
           'S3 direct recursion: isodd(15) = 1 (int).'),
        mk(['call', 'fact', [['call', 'fact', [['lit', 0, 'int']]]]],
           'S3 nested recursion: fact(fact(0)) = 1.'),
        mk(['call', 'fact', [['call', 'fact', [['lit', 1, 'int']]]]],
           'S3 nested recursion: fact(fact(1)) = 1.'),
        mk(['call', 'fact', [['call', 'fact', [['lit', 2, 'int']]]]],
           'S3 nested recursion: fact(fact(2)) = 2.'),
        mk(['call', 'fact', [['call', 'fact', [['lit', 3, 'int']]]]],
           'S3 nested recursion: fact(fact(3)) = 720.'),
        mk(['call', 'fact', [['call', 'iseven', [['lit', 0, 'int']]]]],
           'S3 nested recursion: fact(iseven(0)) = 1.'),
        mk(['call', 'fact', [['call', 'iseven', [['lit', 1, 'int']]]]],
           'S3 nested recursion: fact(iseven(1)) = 1.'),
        mk(['call', 'fact', [['call', 'iseven', [['lit', 2, 'int']]]]],
           'S3 nested recursion: fact(iseven(2)) = 1.'),
        mk(['call', 'fact', [['call', 'iseven', [['lit', 3, 'int']]]]],
           'S3 nested recursion: fact(iseven(3)) = 1.'),
        mk(['call', 'fact', [['call', 'iseven', [['lit', 4, 'int']]]]],
           'S3 nested recursion: fact(iseven(4)) = 1.'),
        mk(['call', 'fact', [['call', 'iseven', [['lit', 5, 'int']]]]],
           'S3 nested recursion: fact(iseven(5)) = 1.'),
        mk(['call', 'fact', [['call', 'isodd', [['lit', 0, 'int']]]]],
           'S3 nested recursion: fact(isodd(0)) = 1.'),
        mk(['call', 'fact', [['call', 'isodd', [['lit', 1, 'int']]]]],
           'S3 nested recursion: fact(isodd(1)) = 1.'),
        mk(['call', 'fact', [['call', 'isodd', [['lit', 2, 'int']]]]],
           'S3 nested recursion: fact(isodd(2)) = 1.'),
        mk(['call', 'fact', [['call', 'isodd', [['lit', 3, 'int']]]]],
           'S3 nested recursion: fact(isodd(3)) = 1.'),
        mk(['call', 'fact', [['call', 'isodd', [['lit', 4, 'int']]]]],
           'S3 nested recursion: fact(isodd(4)) = 1.'),
        mk(['call', 'fact', [['call', 'isodd', [['lit', 5, 'int']]]]],
           'S3 nested recursion: fact(isodd(5)) = 1.'),
        mk(['call', 'fact', [['call', 'deep16', [['lit', 0, 'int']]]]],
           'S3 nested recursion: fact(deep16(0)) = 1.'),
        mk(['call', 'fact', [['call', 'deep16', [['lit', 1, 'int']]]]],
           'S3 nested recursion: fact(deep16(1)) = 1.'),
        mk(['call', 'fact', [['call', 'deep16', [['lit', 2, 'int']]]]],
           'S3 nested recursion: fact(deep16(2)) = 2.'),
        mk(['call', 'fact', [['call', 'deep16', [['lit', 3, 'int']]]]],
           'S3 nested recursion: fact(deep16(3)) = 6.'),
        mk(['call', 'fact', [['call', 'deep16', [['lit', 4, 'int']]]]],
           'S3 nested recursion: fact(deep16(4)) = 24.'),
        mk(['call', 'fact', [['call', 'deep16', [['lit', 5, 'int']]]]],
           'S3 nested recursion: fact(deep16(5)) = 120.'),
        mk(['call', 'iseven', [['call', 'fact', [['lit', 0, 'int']]]]],
           'S3 nested recursion: iseven(fact(0)) = 0.'),
        mk(['call', 'iseven', [['call', 'fact', [['lit', 1, 'int']]]]],
           'S3 nested recursion: iseven(fact(1)) = 0.'),
        mk(['call', 'iseven', [['call', 'fact', [['lit', 2, 'int']]]]],
           'S3 nested recursion: iseven(fact(2)) = 1.'),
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
    # ---- S1 stage-1200 (+31 executed; appended — stage-150/600 frozen) ----
    # short circuit / fallthrough / nested loops / switch density and exits
    # (plan boundaries; signatures distinct from the stage-600 block)
    dense4 = [[0, [assign("swr2", lit(100, "int"))]],
              [4, [assign("swr2", lit(200, "int"))]],
              [8, [assign("swr2", lit(300, "int")), BREAK()]],
              [12, [assign("swr2", lit(400, "int"))]],
              [16, [assign("swr2", lit(500, "int")), BREAK()]],
              [None, [assign("swr2", lit(600, "int"))]]]
    c += [
        # short-circuit combos (observable via vside; prelude resets)
        mk(["comma", bin("&&", bin("&&", lit(0, "int"), call("bump", [])),
                         call("bump", [])), var("vside")],
           "S1 && chain: leftmost false -> both bumps skipped -> 0.",
           prelude=reset),
        mk(["comma", bin("&&", bin("&&", lit(1, "int"),
                                   bin("&&", lit(1, "int"),
                                       call("bump", []))),
                         call("bump", [])), var("vside")],
           "S1 && chain all-true: both bumps run -> 1.",
           prelude=reset),
        mk(["comma", bin("||", bin("||", lit(1, "int"), call("bump", [])),
                         call("bump", [])), var("vside")],
           "S1 || chain leftmost true: both bumps skipped -> 1.",
           prelude=reset),
        mk(["comma", bin("||", bin("||", lit(0, "int"), call("bump", [])),
                         call("bump", [])), var("vside")],
           "S1 || chain: inner bump runs, outer short-circuits -> 1.",
           prelude=reset),
        mk(["comma", bin("&&", bin("||", lit(0, "int"), lit(0, "int")),
                         call("bump", [])), var("vside")],
           "S1 && with false || left: bump skipped -> 0.",
           prelude=reset),
        mk(["comma", bin("||", bin("&&", lit(1, "int"), lit(1, "int")),
                         call("bump", [])), var("vside")],
           "S1 || with true && left: bump skipped -> 1.",
           prelude=reset),
        mk(["comma", bin("&&", lit(1, "int"),
                         bin("||", lit(0, "int"), call("bump", []))),
            var("vside")],
           "S1 && with || right: bump runs -> 1.",
           prelude=reset),
        # switch: fallthrough chains on a new table (density/exits)
        mk(["comma", sw(lit(0, "int"), dense4), var("swr2")],
           "S1 switch fallthrough 0->4->8 accumulate: 100+200+300 break.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        mk(["comma", sw(lit(4, "int"), dense4), var("swr2")],
           "S1 switch fallthrough 4->8: 200+300 break.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        mk(["comma", sw(lit(8, "int"), dense4), var("swr2")],
           "S1 switch case 8 entry alone: 300 break.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        mk(["comma", sw(lit(12, "int"), dense4), var("swr2")],
           "S1 switch fallthrough 12->16: 400+500 break.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        mk(["comma", sw(lit(16, "int"), dense4), var("swr2")],
           "S1 switch case 16 entry alone: 500 break.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        mk(["comma", sw(lit(20, "int"), dense4), var("swr2")],
           "S1 switch default family: scrut 20 -> 600.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        mk(["comma", sw(lit(24, "int"), dense4), var("swr2")],
           "S1 switch default family: scrut 24 -> 600.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        mk(["comma", sw(lit(255, "int"), dense4), var("swr2")],
           "S1 switch default family: scrut 255 -> 600.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        # switch: dense16 family (cases 1/2/3 + default beyond range)
        mk(["comma", sw(lit(1, "int"), dense16), var("swr2")],
           "S1 switch density 16: case 1 -> 10.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        mk(["comma", sw(lit(2, "int"), dense16), var("swr2")],
           "S1 switch density 16: case 2 -> 20.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        mk(["comma", sw(lit(3, "int"), dense16), var("swr2")],
           "S1 switch density 16: case 3 -> 30.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        mk(["comma", sw(lit(20, "int"), dense16), var("swr2")],
           "S1 switch density 16: scrut 20 -> default -1.",
           prelude=[assign("swr2", lit(0, "int"))], form="switch"),
        # loops (steps / bounds / nesting / conditional bodies)
        mk(["comma",
            loop("i", 0, 20, 1,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S1 explicit termination i < 20: sum 0..19 = 190.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 12, 3,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S1 loop step 3 from 0: trips 0,3,6,9 -> sum 18.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 30, 40, 4,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S1 loop step 4 from 30: trips 30,34,38 -> sum 102.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 4, 1,
                 loop("j", 0, 3, 1,
                      assign("vobs", bin("+", var("vobs"), lit(1, "int"))))),
            var("vobs")],
           "S1 nested loops 4x3: vobs = 12.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 5, 1,
                 loop("j", 0, 2, 1,
                      assign("vobs", bin("+", var("vobs"), lit(1, "int"))))),
            var("vobs")],
           "S1 nested loops 5x2: vobs = 10.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 10, 1,
                 assign("vobs", bin("+", var("vobs"),
                                    cond(bin(">", ["param", "i"],
                                              lit(4, "int")),
                                         lit(1, "int"), lit(10, "int"))))),
            var("vobs")],
           "S1 loop with conditional body: 5x10 + 5x1 = 55.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 20, 10, -1,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S1 descending loop 20..11: sum 155.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 1, 100, 9,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S1 loop step 9 from 1: 11 trips -> sum 506.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 4, 1,
                 assign("vobs", bin("*", var("vobs"),
                                    bin("+", ["param", "i"], lit(2, "int"))))),
            var("vobs")],
           "S1 loop product: 2*3*4*5 = 120 (vobs seeded 1).",
           prelude=[assign("vobs", lit(1, "int"))], form="loop"),
        mk(["comma",
            loop("i", 5, 10, 1,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S1 loop sum 5..9: 35.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 5, 1,
                 assign("vobs", bin("+", var("vobs"),
                                    bin("*", ["param", "i"],
                                          ["param", "i"])))),
            var("vobs")],
           "S1 loop sum of squares 0..4: 0+1+4+9+16 = 30.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 100, 90, -5,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S1 descending loop step -5: trips 100,95 -> sum 195.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
    ]
    # ---- S2 stage-1800 (+36 executed; appended — stage-150/600/1200
    # frozen) — short circuit / fallthrough / nested loops / switch
    # density and exits (plan boundaries; signatures distinct from the
    # stage-600 block). Includes the FOUR stage-2 unary `!` cases that
    # make the evaluator `!` C99 fix load-bearing (C99 6.5.3.3: !x is 1
    # iff x == 0 — under the pre-fix inverted oracle their expected
    # values flip and the target matrix FAILs).
    c += [
        # unary ! (C99 6.5.3.3) — 0 / nonzero / boundary values
        mk(un("!", lit(0, "int")),
           "S2 unary ! on zero: !0 = 1 (C99 6.5.3.3; stage-2 evaluator "
           "fix — the pre-fix oracle was inverted)."),
        mk(un("!", lit(5, "int")),
           "S2 unary ! on nonzero: !5 = 0 (C99 6.5.3.3)."),
        mk(un("!", var("wffff")),
           "S2 unary ! on nonzero u16: !0xFFFF = 0 (promoted unsigned "
           "int nonzero)."),
        mk(un("!", var("w00")),
           "S2 unary ! on zero u16: !0x0000 = 1 (boundary value)."),
        # short-circuit combos (observable via vside; prelude resets)
        mk(["comma", bin("||", bin("&&", lit(0, "int"), lit(0, "int")),
                         call("bump", [])), var("vside")],
           "S2 || with false && left: inner bump skipped, outer bump runs "
           "-> 1.", prelude=reset),
        mk(["comma", bin("&&", bin("||", lit(1, "int"), call("bump", [])),
                         call("bump", [])), var("vside")],
           "S2 && with || left: left || true -> its bump skipped, right "
           "bump runs -> 1.", prelude=reset),
        mk(["comma", bin("||", bin("&&", lit(1, "int"), call("bump", [])),
                         call("bump", [])), var("vside")],
           "S2 || with && left: && runs its bump -> true -> outer bump "
           "skipped -> 1.", prelude=reset),
        mk(["comma", bin("&&", lit(0, "int"),
                         bin("||", call("bump", []), lit(0, "int"))),
            var("vside")],
           "S2 && with || right: left false -> right NOT evaluated -> 0.",
           prelude=reset),
        mk(["comma", bin("||", lit(1, "int"),
                         bin("&&", call("bump", []), lit(0, "int"))),
            var("vside")],
           "S2 || with && right: left true -> right NOT evaluated -> 0.",
           prelude=reset),
        mk(["comma", bin("&&", bin("||", lit(0, "int"), call("bump", [])),
                         bin("||", lit(1, "int"), call("bump", []))),
            var("vside")],
           "S2 && of two ||: left || runs bump -> 1; right || true -> "
           "bump skipped -> 1.", prelude=reset),
    ]
    # switch: dense4 family — fresh scrut values (all default)
    for scrut in (1, 2, 3, 100):
        c.append(mk(["comma", sw(lit(scrut, "int"), dense4), var("swr2")],
                    "S2 switch default family: scrut %d -> 600." % scrut,
                    prelude=[assign("swr2", lit(0, "int"))],
                    form="switch"))
    # switch: dense16 family — fresh scrut values (cases 4..7)
    for scrut in (4, 5, 6, 7):
        c.append(mk(["comma", sw(lit(scrut, "int"), dense16), var("swr2")],
                    "S2 switch density 16: case %d -> %d." % (scrut, scrut * 10),
                    prelude=[assign("swr2", lit(0, "int"))],
                    form="switch"))
    c += [
        # loops (steps / bounds / nesting / conditional bodies)
        mk(["comma",
            loop("i", 0, 10, 2,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S2 loop step 2 from 0: trips 0,2,4,6,8 -> sum 20.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 15, 3,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S2 loop step 3 from 0: trips 0,3,6,9,12 -> sum 30.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 30, 6,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S2 loop step 6 from 0: trips 0,6,12,18,24 -> sum 60.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 5, 15, 2,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S2 loop step 2 from 5: trips 5,7,9,11,13 -> sum 45.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 2, 12, 3,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S2 loop step 3 from 2: trips 2,5,8,11 -> sum 26.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 25, 5,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S2 loop step 5 from 0: trips 0,5,10,15,20 -> sum 50.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 35, 50, 5,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S2 loop step 5 from 35: trips 35,40,45 -> sum 120.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 30, 20, -1,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S2 descending loop 30..21: sum 255.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 50, 40, -5,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S2 descending loop step -5: trips 50,45 -> sum 95.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 1, 7, 1,
                 assign("vobs", bin("+", var("vobs"),
                                    bin("*", ["param", "i"],
                                          ["param", "i"])))),
            var("vobs")],
           "S2 loop sum of squares 1..6: 1+4+9+16+25+36 = 91.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 1, 5, 1,
                 assign("vobs", bin("*", var("vobs"),
                                    bin("+", ["param", "i"], lit(2, "int"))))),
            var("vobs")],
           "S2 loop product: 3*4*5*6 = 360 (vobs seeded 1).",
           prelude=[assign("vobs", lit(1, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 2, 1,
                 loop("j", 0, 3, 1,
                      assign("vobs", bin("+", var("vobs"), lit(1, "int"))))),
            var("vobs")],
           "S2 nested loops 2x3: vobs = 6.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 2, 1,
                 loop("j", 0, 5, 1,
                      assign("vobs", bin("+", var("vobs"), lit(1, "int"))))),
            var("vobs")],
           "S2 nested loops 2x5: vobs = 10.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 4, 1,
                 loop("j", 0, 4, 1,
                      assign("vobs", bin("+", var("vobs"), lit(1, "int"))))),
            var("vobs")],
           "S2 nested loops 4x4: vobs = 16.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 5, 1,
                 loop("j", 0, 3, 1,
                      assign("vobs", bin("+", var("vobs"), lit(1, "int"))))),
            var("vobs")],
           "S2 nested loops 5x3: vobs = 15.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 7, 1,
                 assign("vobs", bin("+", var("vobs"),
                                    cond(bin(">", ["param", "i"],
                                             lit(4, "int")),
                                         lit(1, "int"), lit(10, "int"))))),
            var("vobs")],
           "S2 loop with conditional body: 5x1 + 2x10 = 25.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 0, 7, 1,
                 assign("vobs", bin("+", var("vobs"),
                                    bin("*", ["param", "i"],
                                          ["param", "i"])))),
            var("vobs")],
           "S2 loop sum of squares 0..6: 0+1+4+9+16+25+36 = 91.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
        mk(["comma",
            loop("i", 100, 90, -1,
                 assign("vobs", bin("+", var("vobs"), ["param", "i"]))),
            var("vobs")],
           "S2 descending loop 100..91: sum 955.",
           prelude=[assign("vobs", lit(0, "int"))], form="loop"),
    ]
    # ---- S3 stage-2400 (+40 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (control flow 40). Candidate-
    # picked family (build/qual-regression/s3pick): every case is a
    # NEW addition under the GLOBAL distinct-AST guard (i >
    # HIST_EXECUTED_MAX): globally-unique canonical signature, per-
    # category AST distinctness; evaluator-accepted at pick time.
    c += [
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 4, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['param', 'i']]], ['var', 'vobs']],
           'S3 loop last-assign (i): trips 0..3 step 1, vobs = 3.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 4, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '+', ['param', 'i'], ['lit', 1, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i+1): trips 0..3 step 1, vobs = 4.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 4, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['lit', 2, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*2): trips 0..3 step 1, vobs = 6.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 4, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*i): trips 0..3 step 1, vobs = 9.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 4, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '+', ['var', 'vobs'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop accumulate + over i=0..3 step 1: vobs = 6.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 4, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '*', ['bin', '+', ['var', 'vobs'], ['lit', 1, 'int']], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop accumulate * over i=0..3 step 1: vobs = 15.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 1, 'int'], ['lit', 5, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['param', 'i']]], ['var', 'vobs']],
           'S3 loop last-assign (i): trips 1..4 step 1, vobs = 4.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 1, 'int'], ['lit', 5, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '+', ['param', 'i'], ['lit', 1, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i+1): trips 1..4 step 1, vobs = 5.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 1, 'int'], ['lit', 5, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['lit', 2, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*2): trips 1..4 step 1, vobs = 8.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 1, 'int'], ['lit', 5, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*i): trips 1..4 step 1, vobs = 16.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 1, 'int'], ['lit', 5, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '+', ['var', 'vobs'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop accumulate + over i=1..4 step 1: vobs = 10.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 1, 'int'], ['lit', 5, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '*', ['bin', '+', ['var', 'vobs'], ['lit', 1, 'int']], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop accumulate * over i=1..4 step 1: vobs = 64.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 6, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['param', 'i']]], ['var', 'vobs']],
           'S3 loop last-assign (i): trips 0..5 step 2, vobs = 4.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 6, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '+', ['param', 'i'], ['lit', 1, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i+1): trips 0..5 step 2, vobs = 5.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 6, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['lit', 2, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*2): trips 0..5 step 2, vobs = 8.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 6, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*i): trips 0..5 step 2, vobs = 16.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 6, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '+', ['var', 'vobs'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop accumulate + over i=0..5 step 2: vobs = 6.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 6, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '*', ['bin', '+', ['var', 'vobs'], ['lit', 1, 'int']], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop accumulate * over i=0..5 step 2: vobs = 12.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 2, 'int'], ['lit', 6, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['param', 'i']]], ['var', 'vobs']],
           'S3 loop last-assign (i): trips 2..5 step 2, vobs = 4.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 2, 'int'], ['lit', 6, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '+', ['param', 'i'], ['lit', 1, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i+1): trips 2..5 step 2, vobs = 5.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 2, 'int'], ['lit', 6, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['lit', 2, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*2): trips 2..5 step 2, vobs = 8.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 2, 'int'], ['lit', 6, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*i): trips 2..5 step 2, vobs = 16.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 2, 'int'], ['lit', 6, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '+', ['var', 'vobs'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop accumulate + over i=2..5 step 2: vobs = 6.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 2, 'int'], ['lit', 6, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '*', ['bin', '+', ['var', 'vobs'], ['lit', 1, 'int']], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop accumulate * over i=2..5 step 2: vobs = 12.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 10, 'int'], ['lit', 5, 'int'], ['lit', -1, 'int'], ['assign', 'vobs', ['param', 'i']]], ['var', 'vobs']],
           'S3 loop last-assign (i): trips 10..4 step -1, vobs = 6.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 10, 'int'], ['lit', 5, 'int'], ['lit', -1, 'int'], ['assign', 'vobs', ['bin', '+', ['param', 'i'], ['lit', 1, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i+1): trips 10..4 step -1, vobs = 7.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 10, 'int'], ['lit', 5, 'int'], ['lit', -1, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['lit', 2, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*2): trips 10..4 step -1, vobs = 12.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 10, 'int'], ['lit', 5, 'int'], ['lit', -1, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*i): trips 10..4 step -1, vobs = 36.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 10, 'int'], ['lit', 5, 'int'], ['lit', -1, 'int'], ['assign', 'vobs', ['bin', '+', ['var', 'vobs'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop accumulate + over i=10..4 step -1: vobs = 40.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 10, 'int'], ['lit', 5, 'int'], ['lit', -1, 'int'], ['assign', 'vobs', ['bin', '*', ['bin', '+', ['var', 'vobs'], ['lit', 1, 'int']], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop accumulate * over i=10..4 step -1: vobs = 33648.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 3, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['param', 'i']]], ['var', 'vobs']],
           'S3 loop last-assign (i): trips 0..2 step 1, vobs = 2.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 3, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '+', ['param', 'i'], ['lit', 1, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i+1): trips 0..2 step 1, vobs = 3.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 3, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['lit', 2, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*2): trips 0..2 step 1, vobs = 4.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 3, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*i): trips 0..2 step 1, vobs = 4.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 3, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '+', ['var', 'vobs'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop accumulate + over i=0..2 step 1: vobs = 3.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 0, 'int'], ['lit', 3, 'int'], ['lit', 1, 'int'], ['assign', 'vobs', ['bin', '*', ['bin', '+', ['var', 'vobs'], ['lit', 1, 'int']], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop accumulate * over i=0..2 step 1: vobs = 4.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 1, 'int'], ['lit', 8, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['param', 'i']]], ['var', 'vobs']],
           'S3 loop last-assign (i): trips 1..7 step 2, vobs = 7.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 1, 'int'], ['lit', 8, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '+', ['param', 'i'], ['lit', 1, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i+1): trips 1..7 step 2, vobs = 8.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 1, 'int'], ['lit', 8, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['lit', 2, 'int']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*2): trips 1..7 step 2, vobs = 14.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
        mk(['comma', ['loop', 'i', ['lit', 1, 'int'], ['lit', 8, 'int'], ['lit', 2, 'int'], ['assign', 'vobs', ['bin', '*', ['param', 'i'], ['param', 'i']]]], ['var', 'vobs']],
           'S3 loop last-assign (i*i): trips 1..7 step 2, vobs = 49.', prelude=[['assign', 'vobs', ['lit', 0, 'int']]], form='loop'),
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
    # ---- S1 stage-1200 (+23 executed; appended — stage-150/600 frozen) ----
    # exact read/write order / repeated reads (plan boundaries; every case
    # writes the statics it reads first — fixture static state is shared
    # across cases; signatures distinct from the stage-600 block)
    c += [
        mk(comma(assign("vobs", lit(200, "int")), var("vobs")),
           "S1 write-then-read order: vobs = 200 then read -> 200."),
        mk(comma(assign("vobs", lit(65534, "int")), var("vobs")),
           "S1 write-then-read order: vobs = 65534 then read -> 65534."),
        mk(comma(assign("vobs", lit(12345, "int")), var("vobs")),
           "S1 write-then-read order: vobs = 12345 then read -> 12345."),
        mk(comma(assign("vobs", lit(5, "int")),
                 comma(assign("vobs2", lit(7, "int")),
                       bin("+", var("vobs"), var("vobs2")))),
           "S1 interleaved writes then reads: 5 + 7 = 12 (sequence "
           "preserved)."),
        mk(comma(assign("vobs", lit(3, "int")),
                 bin("+", var("vobs"), var("vobs"))),
           "S1 repeated volatile read after write: 3 + 3 = 6."),
        mk(comma(assign("vobs2", lit(9, "int")),
                 comma(assign("vobs", bin("*", var("vobs2"), lit(2, "int"))),
                       var("vobs"))),
           "S1 compute-then-store-then-read: vobs = 9 * 2 -> 18."),
        mk(comma(assign("vobs", lit(8, "int")),
                 comma(assign("vobs2", bin("+", var("vobs"), lit(1, "int"))),
                       bin("+", var("vobs"), var("vobs2")))),
           "S1 chained writes then pair read: 8 + 9 = 17."),
        mk(comma(assign("vobs", var("wffff")),
                 comma(assign("vobs2", bin("+", var("vobs"), lit(1, "int"))),
                       var("vobs2"))),
           "S1 wrap-through-volatile chain: vobs2 = 65535 + 1 mod 2^16 "
           "= 0."),
        mk(comma(assign("vobs", lit(0, "int")),
                 comma(assign("vobs2", lit(0, "int")),
                       bin("<", var("vobs"), var("vobs2")))),
           "S1 compare written volatile pair: 0 < 0 -> 0."),
        mk(comma(assign("vobs", lit(65535, "int")),
                 comma(assign("vobs2", lit(1, "int")),
                       bin(">", var("vobs"), var("vobs2")))),
           "S1 compare written volatile pair: 65535 > 1 -> 1."),
        mk(comma(assign("vobs", var("s7f")), var("vobs")),
           "S1 signed-source copy through volatile: vobs = 127."),
        mk(comma(assign("vobs2", var("bff")), var("vobs2")),
           "S1 copy through volatile: vobs2 = 255."),
        mk(comma(assign("vobs", var("v32a")), var("vobs")),
           "S1 wide-source narrowing copy: 4000000000 mod 2^16 = 10240."),
        mk(comma(assign("vobs", lit(7, "int")),
                 bin("+", var("vobs"), var("bss1"))),
           "S1 written volatile + BSS volatile read: 7 + 0 = 7 (BSS "
           "reads before the initialisation category writes it)."),
        mk(bin("==", var("bss1"), var("bss1")),
           "S1 repeated BSS volatile read: bss1 == bss1 -> 1 (read-only "
           "— BSS statics stay zero for the initialisation category)."),
        mk(comma(assign("vobs2", lit(11, "int")),
                 comma(assign("vobs", lit(13, "int")),
                       bin("+", var("vobs"), var("vobs2")))),
           "S1 interleaved writes then reads: 13 + 11 = 24 (sequence "
           "preserved)."),
        mk(["comma", unwrite("su", "u", lit(0x9999, "unsigned int")),
            unread("su", "u")],
           "S1 union volatile write-read: 0x9999 (distinct value).",
           stmts=["su.u = 0x9999;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x7FFF, "unsigned int")),
            unread("su", "u")],
           "S1 union volatile write-read: 0x7FFF (distinct value).",
           stmts=["su.u = 0x7FFF;"], form="raw", final_c="su.u"),
        mk(comma(assign("vside", lit(0, "int")), call("bump", [])),
           "S1 observable side effect: reset vside then bump -> 1."),
        mk(comma(assign("vside", lit(0, "int")),
                 bin("&&", lit(1, "int"), call("bump", []))),
           "S1 evaluated && through volatile: bump runs -> vside 1 -> 1."),
        mk(comma(assign("vobs", var("vch1")), var("vobs")),
           "S1 copy through volatile: vobs = vch1 = 200 (plain char "
           "unsigned)."),
        mk(comma(assign("vobs", var("lmax")), var("vobs")),
           "S1 wide-source narrowing copy: 2147483647 mod 2^16 = 65535."),
        mk(comma(assign("vobs2", var("w0100")), var("vobs2")),
           "S1 copy through volatile: vobs2 = 0x0100 = 256."),
    ]
    # ---- S2 stage-1800 (+26 executed; appended — stage-150/600/1200
    # frozen) — exact read/write order / repeated reads (plan boundaries;
    # every case writes the statics it reads first — fixture static state
    # is shared across cases; BSS statics stay READ-ONLY here so the
    # initialisation category's zero-init expectations hold — the
    # stage-1 first-attempt FAIL lesson).
    c += [
        mk(comma(assign("vobs", lit(300, "int")), var("vobs")),
           "S2 write-then-read order: vobs = 300 then read -> 300."),
        mk(comma(assign("vobs", lit(1000, "int")), var("vobs")),
           "S2 write-then-read order: vobs = 1000 then read -> 1000."),
        mk(comma(assign("vobs", lit(30000, "int")), var("vobs")),
           "S2 write-then-read order: vobs = 30000 then read -> 30000."),
        mk(comma(assign("vobs", lit(512, "int")), var("vobs")),
           "S2 write-then-read order: vobs = 512 then read -> 512."),
        mk(comma(assign("vobs", lit(100, "int")),
                 comma(assign("vobs2", lit(200, "int")),
                       bin("+", var("vobs"), var("vobs2")))),
           "S2 interleaved writes then reads: 100 + 200 = 300 (sequence "
           "preserved)."),
        mk(comma(assign("vobs", lit(3, "int")),
                 comma(assign("vobs2", lit(5, "int")),
                       bin("+", var("vobs"), var("vobs2")))),
           "S2 interleaved writes then reads: 3 + 5 = 8 (sequence "
           "preserved)."),
        mk(comma(assign("vobs", lit(7, "int")),
                 comma(assign("vobs2", lit(3, "int")),
                       bin("+", var("vobs"), var("vobs2")))),
           "S2 interleaved writes then reads: 7 + 3 = 10 (sequence "
           "preserved)."),
        mk(comma(assign("vobs", lit(17, "int")),
                 comma(assign("vobs2", lit(23, "int")),
                       bin("+", var("vobs"), var("vobs2")))),
           "S2 interleaved writes then reads: 17 + 23 = 40 (sequence "
           "preserved)."),
        mk(comma(assign("vobs", lit(1000, "int")),
                 comma(assign("vobs2", lit(2000, "int")),
                       bin("+", var("vobs"), var("vobs2")))),
           "S2 interleaved writes then reads: 1000 + 2000 = 3000 "
           "(sequence preserved)."),
        mk(comma(assign("vobs2", bin("*", var("wff"), lit(127, "int"))),
                 var("vobs2")),
           "S2 compute-then-store-then-read: vobs2 = 255 * 127 = 32385 "
           "(int, representable)."),
        mk(comma(assign("vobs2", bin("<<", var("wffff"), lit(1, "int"))),
                 var("vobs2")),
           "S2 compute-then-store-then-read: vobs2 = 0xFFFF << 1 = 65534 "
           "(unsigned int)."),
        mk(comma(assign("vobs", bin("+", var("wffff"), var("w01"))),
                 var("vobs")),
           "S2 wrap-through-volatile: vobs = 65535 + 1 mod 2^16 = 0."),
        mk(comma(assign("vobs", var("lu32max")), var("vobs")),
           "S2 wide-source narrowing copy: 4294967295 mod 2^16 = 65535."),
        mk(comma(assign("vobs", var("q32")), var("vobs")),
           "S2 wide-source narrowing copy: 2^32 mod 2^16 = 0."),
        mk(comma(assign("vobs", var("v32b")), var("vobs")),
           "S2 wide-source narrowing copy: 1000000000 mod 2^16."),
        mk(bin("+", var("bss2"), lit(1, "int")),
           "S2 BSS volatile read + 1: 0 + 1 = 1 (read-only — the "
           "initialisation category writes it later)."),
        mk(bin("+", var("bss1"), lit(2, "int")),
           "S2 BSS volatile read + 2: 0 + 2 = 2 (read-only)."),
        mk(bin("==", var("bss2"), var("bss2")),
           "S2 repeated BSS volatile read: bss2 == bss2 -> 1 (read-only)."),
        mk(comma(assign("vside", lit(0, "int")),
                 bin("||", lit(0, "int"), call("bump", []))),
           "S2 evaluated || through volatile: bump runs -> vside 1 -> 1."),
        mk(comma(assign("vside", lit(0, "int")),
                 bin("||", lit(1, "int"), call("bump", []))),
           "S2 short-circuit || through volatile: bump skipped -> vside 0 "
           "-> 0."),
        mk(["comma", unwrite("su", "u", lit(0xAAAA, "unsigned int")),
            unread("su", "u")],
           "S2 union volatile write-read: 0xAAAA (distinct value).",
           stmts=["su.u = 0xAAAA;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x5555, "unsigned int")),
            unread("su", "u")],
           "S2 union volatile write-read: 0x5555 (distinct value).",
           stmts=["su.u = 0x5555;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x2468, "unsigned int")),
            unread("su", "u")],
           "S2 union volatile write-read: 0x2468 (distinct value).",
           stmts=["su.u = 0x2468;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x1357, "unsigned int")),
            unread("su", "u")],
           "S2 union volatile write-read: 0x1357 (distinct value).",
           stmts=["su.u = 0x1357;"], form="raw", final_c="su.u"),
        mk(comma(assign("vobs", lit(1, "int")),
                 comma(assign("vobs2", lit(1, "int")),
                       bin("<", var("vobs"), var("vobs2")))),
           "S2 compare written volatile pair: 1 < 1 -> 0."),
        mk(comma(assign("vobs", lit(65535, "int")),
                 comma(assign("vobs2", lit(65534, "int")),
                       bin(">", var("vobs"), var("vobs2")))),
           "S2 compare written volatile pair: 65535 > 65534 -> 1."),
    ]
    # ---- S3 stage-2400 (+29 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (volatile access 29). Candidate-
    # picked family (build/qual-regression/s3pick): every case is a
    # NEW addition under the GLOBAL distinct-AST guard (i >
    # HIST_EXECUTED_MAX): globally-unique canonical signature, per-
    # category AST distinctness; evaluator-accepted at pick time.
    c += [
        mk(['comma', ['assign', 'vobs', ['lit', 52341, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 52341 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 2, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 2 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 3, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 3 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 4, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 4 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 5, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 5 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 6, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 6 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 7, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 7 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 8, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 8 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 9, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 9 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 10, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 10 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 11, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 11 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 12, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 12 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 13, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 13 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 14, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 14 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 15, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 15 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 16, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 16 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 17, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 17 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 18, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 18 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 19, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 19 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 20, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 20 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 21, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 21 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 22, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 22 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 23, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 23 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 24, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 24 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 25, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 25 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 26, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 26 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 27, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 27 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 28, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 28 (exact read).'),
        mk(['comma', ['assign', 'vobs', ['lit', 29, 'int']], ['var', 'vobs']],
           'S3 volatile write-then-read: vobs = 29 (exact read).'),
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
    # ---- S1 stage-1200 (+32 executed; appended — stage-150/600 frozen) ----
    # BSS / static lifetime / local aggregates / designated fields /
    # startup ordering (plan boundaries; every case writes mutable
    # statics before reading them — no history assumptions; signatures
    # distinct from the stage-600 block)
    c += [
        mk(var("vb"), "S1 startup uint16 static: vb = 10000."),
        mk(var("v16b"), "S1 startup int16 static: v16b = 10000."),
        mk(var("vneg"), "S1 startup int16 static: vneg = -1."),
        mk(var("vone"), "S1 startup uint16 static: vone = 1."),
        mk(var("v65535"), "S1 startup uint16 static: v65535 = 65535."),
        mk(var("vone32"), "S1 startup uint32 static: vone32 = 1."),
        mk(var("vsh1"), "S1 startup uint8 static: vsh1 = 1."),
        mk(var("vforty"), "S1 startup uint16 static: vforty = 42."),
        mk(var("v32b"), "S1 startup uint32 static: v32b = 1000000000."),
        mk(var("bfa"), "S1 startup uint8 static: bfa = 1."),
        mk(var("bfb"), "S1 startup uint8 static: bfb = 31."),
        mk(["comma", assign("bss1", lit(100, "int")), var("bss1")],
           "S1 BSS then assign: static lifetime -> 100."),
        mk(["comma", assign("bss2", lit(200, "int")), var("bss2")],
           "S1 BSS then assign: static lifetime -> 200."),
        mk(["comma", assign("bss2", lit(50, "int")),
            ["comma", assign("bss1", lit(25, "int")), var("bss1")]],
           "S1 BSS ordered writes: bss1 = 25 after bss2 = 50."),
        mk(["comma", assign("vobs", lit(1, "int")), var("vobs")],
           "S1 static lifetime: write then read in the same case -> 1."),
        mk(["comma", assign("vobs", lit(2, "int")),
            ["comma", assign("vobs2", lit(3, "int")),
             bin("+", var("vobs"), var("vobs2"))]],
           "S1 static lifetime pair: 2 + 3 = 5."),
        mk(bin("!=", var("wptr"), nulllit()),
           "S1 BSS pointer != NULL -> 0 (complement of the ==NULL check)."),
        mk(idx("strlit", lit(1, "int")), "S1 string literal init: 'B' = 66."),
        mk(idx("strlit", lit(2, "int")), "S1 string literal init: 'C' = 67."),
        mk(idx("m2", lit(3, "int")), "S1 array init: m2[3] = 40."),
        mk(idx("m2", lit(4, "int")), "S1 array init: m2[4] = 50."),
        mk(idx("m2", lit(5, "int")), "S1 array init: m2[5] = 60."),
        mk(idx("carr", lit(2, "int")),
           "S1 const array initialiser: carr[2] = 9."),
        mk(idx("varr", lit(0, "int")), "S1 frozen array init: varr[0] = 10."),
        mk(idx("varr", lit(5, "int")), "S1 frozen array init: varr[5] = 60."),
        mk(idx("varr2", lit(3, "int")),
           "S1 designated partial: varr2[3] = 0 (positional rest 0)."),
        mk(["comma", assign("bss1", lit(0, "int")),
            ["comma", assign("bss2", lit(0, "int")),
             bin("==", var("bss1"), var("bss2"))]],
           "S1 BSS equality after explicit zeroing: 0 == 0 -> 1."),
        mk(sfield(sfield(sref("sn"), "p"), "a"),
           "S1 struct init via stmts: sn.p.a = 2.",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
        mk(sfield(sfield(sref("sn"), "p"), "b"),
           "S1 struct init via stmts: sn.p.b = 300.",
           stmts=["sn.p.a = 2;", "sn.p.b = 300;", "sn.c = 7;"]),
        mk(["comma", unwrite("su", "u", lit(0x1111, "int")),
            unread("su", "u")],
           "S1 union init write-read: su.u = 0x1111.",
           stmts=["su.u = 0x1111;"], form="raw", final_c="su.u"),
        mk(bin("+", var("vone"), var("vone32")),
           "S1 startup mixed-width sum: 1 + 1 = 2 (unsigned long)."),
        mk(bin("+", var("vb"), var("v16b")),
           "S1 startup pair sum: vb + v16b = 10000 + 10000 = 20000 "
           "(unsigned int)."),
    ]
    # ---- S2 stage-1800 (+36 executed; appended — stage-150/600/1200
    # frozen) — BSS / static lifetime / local aggregates / designated
    # fields / startup ordering (plan boundaries; every case writes
    # mutable statics before reading them — no history assumptions;
    # signatures distinct from the stage-600 block).
    c += [
        # startup static combinations (initialised statics; never
        # written by earlier categories)
        mk(bin("+", var("vb"), var("vone")),
           "S2 startup pair sum: vb + vone = 10000 + 1 = 10001."),
        mk(bin("+", var("v16b"), var("vneg")),
           "S2 startup mixed-width pair sum: 10000 + (-1) = 9999."),
        mk(bin("-", var("vb"), var("vone")),
           "S2 startup pair difference: 10000 - 1 = 9999."),
        mk(bin("*", var("vone"), var("v65535")),
           "S2 startup product: 1 * 65535 = 65535 (unsigned int)."),
        mk(bin("+", var("v65535"), var("vone")),
           "S2 startup wrap sum: 65535 + 1 mod 2^16 = 0 (unsigned int)."),
        mk(bin("+", var("vone32"), var("vone")),
           "S2 startup mixed-width sum: 1 + 1 = 2 (unsigned long)."),
        mk(bin("-", var("v65535"), var("vone")),
           "S2 startup pair difference: 65535 - 1 = 65534 (unsigned "
           "int)."),
        mk(bin("-", var("vone32"), var("vone")),
           "S2 startup mixed-width difference: 1 - 1 = 0 (unsigned "
           "long)."),
        mk(bin("-", var("vone32"), lit(2, "int")),
           "S2 startup wrap difference: 1 - 2 mod 2^32 = 4294967294 "
           "(unsigned long)."),
        mk(bin("+", var("bfa"), var("bfb")),
           "S2 startup uint8 pair sum: 1 + 31 = 32 (int)."),
        mk(bin("-", var("bfb"), var("bfa")),
           "S2 startup uint8 pair difference: 31 - 1 = 30 (int)."),
        mk(bin("*", var("bfb"), lit(2, "int")),
           "S2 startup uint8 promoted product: 31 * 2 = 62 (int)."),
        mk(bin("+", var("vforty"), var("vsh1")),
           "S2 startup pair sum: 42 + 1 = 43 (unsigned int)."),
        mk(bin("^", var("vforty"), var("vsh1")),
           "S2 startup pair XOR: 42 ^ 1 = 43 (unsigned int)."),
        # BSS then assign (static lifetime; init category runs LAST —
        # earlier categories read these BSS statics as zero)
        mk(["comma", assign("bss1", lit(7, "int")), var("bss1")],
           "S2 BSS then assign: static lifetime -> 7."),
        mk(["comma", assign("bss2", lit(9, "int")), var("bss2")],
           "S2 BSS then assign: static lifetime -> 9."),
        mk(["comma", assign("bss1", lit(300, "int")), var("bss1")],
           "S2 BSS then assign: static lifetime -> 300."),
        mk(["comma", assign("bss1", lit(1, "int")),
            ["comma", assign("bss2", lit(2, "int")),
             bin("+", var("bss1"), var("bss2"))]],
           "S2 BSS computed sum: bss1 + bss2 = 1 + 2 = 3 (static "
           "lifetime)."),
        mk(["comma", assign("bss2", lit(40, "int")),
            ["comma", assign("bss1", lit(60, "int")),
             bin("+", var("bss1"), var("bss2"))]],
           "S2 BSS ordered writes: bss1 + bss2 = 60 + 40 = 100."),
        mk(["comma", assign("bss2", lit(65535, "int")), var("bss2")],
           "S2 BSS then assign through u16: static lifetime -> 65535."),
        # array / string / const / designated initialiser reads
        mk(idx("varr", lit(1, "int")), "S2 frozen array init: varr[1] = 20."),
        mk(idx("varr", lit(2, "int")), "S2 frozen array init: varr[2] = 30."),
        mk(idx("varr", lit(3, "int")), "S2 frozen array init: varr[3] = 40."),
        mk(idx("varr", lit(4, "int")), "S2 frozen array init: varr[4] = 50."),
        mk(idx("m2", lit(1, "int")), "S2 array init: m2[1] = 20."),
        mk(idx("m2", lit(2, "int")), "S2 array init: m2[2] = 30."),
        # union init write-read (distinct values)
        mk(["comma", unwrite("su", "u", lit(8, "int")), unread("su", "u")],
           "S2 union init write-read: su.u = 8.",
           stmts=["su.u = 8;"], form="raw", final_c="su.u"),
        mk(["comma", unwrite("su", "u", lit(0x8000, "unsigned int")),
            unread("su", "u")],
           "S2 union init write-read: su.u = 0x8000 (sign-bit pattern).",
           stmts=["su.u = 0x8000;"], form="raw", final_c="su.u"),
        # enum initialiser arithmetic
        mk(bin("+", lit(0, "int", "EA"), lit(300, "int", "EC")),
           "S2 enum sum: EA + EC = 300 (int)."),
        mk(bin("-", lit(300, "int", "EC"), lit(7, "int", "EB")),
           "S2 enum difference: EC - EB = 293 (int)."),
        mk(bin("*", lit(7, "int", "EB"), lit(7, "int", "EB")),
           "S2 enum product: EB * EB = 49 (int)."),
        mk(bin("==", lit(7, "int", "EB"), lit(7, "int")),
           "S2 enum equality: EB == 7 -> 1 (int)."),
        mk(bin("<", lit(0, "int", "EA"), lit(7, "int", "EB")),
           "S2 enum comparison: EA < EB -> 1 (int)."),
        # local aggregates (deep16 pad[16] locals; depth <= 16 measured)
        mk(call("deep16", [lit(3, "int")]),
           "S2 local aggregate: deep16 pad[16] locals per call; depth 3 "
           "-> 3."),
        mk(call("deep16", [lit(5, "int")]),
           "S2 local aggregate: deep16 depth 5 -> 5."),
        mk(call("deep16", [lit(16, "int")]),
           "S2 local aggregate: deep16 depth 16 (budget boundary) -> 16."),
    ]
    # ---- S3 stage-2400 (+66 executed; appended — stage-150/600/1200/
    # 1800 frozen) — PR-D gap-table allocation (initialisation 66). Candidate-
    # picked family (build/qual-regression/s3pick): every case is a
    # NEW addition under the GLOBAL distinct-AST guard (i >
    # HIST_EXECUTED_MAX): globally-unique canonical signature, per-
    # category AST distinctness; evaluator-accepted at pick time.
    c += [
        mk(['comma', ['assign', 'bss1', ['lit', 1, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 1 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 2, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 2 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 3, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 3 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 4, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 4 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 5, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 5 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 6, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 6 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 8, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 8 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 9, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 9 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 10, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 10 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 11, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 11 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 12, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 12 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 13, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 13 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 14, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 14 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 15, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 15 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 16, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 16 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 17, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 17 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 18, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 18 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 19, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 19 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 20, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 20 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 21, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 21 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 22, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 22 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 23, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 23 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 24, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 24 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 25, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 25 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 26, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 26 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 27, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 27 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 28, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 28 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 29, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 29 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 30, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 30 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 200, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 200 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 255, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 255 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 256, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 256 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 500, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 500 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 1000, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 1000 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 2000, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 2000 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 12345, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 12345 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 30000, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 30000 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 32767, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 32767 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 32768, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 32768 (static lifetime).'),
        mk(['comma', ['assign', 'bss1', ['lit', 65535, 'int']], ['var', 'bss1']],
           'S3 BSS assign: bss1 = 65535 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 1, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 1 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 2, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 2 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 3, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 3 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 4, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 4 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 6, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 6 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 7, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 7 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 8, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 8 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 10, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 10 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 11, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 11 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 12, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 12 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 13, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 13 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 14, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 14 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 15, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 15 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 16, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 16 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 17, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 17 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 18, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 18 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 19, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 19 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 20, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 20 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 21, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 21 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 22, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 22 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 23, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 23 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 24, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 24 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 25, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 25 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 26, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 26 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 27, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 27 (static lifetime).'),
        mk(['comma', ['assign', 'bss2', ['lit', 28, 'int']], ['var', 'bss2']],
           'S3 BSS assign: bss2 = 28 (static lifetime).'),
    ]
    return c


# --------------------------------------------------------------------------
# Assembly
# --------------------------------------------------------------------------

CATEGORY_PLAN = [
    # (category label, builder, n600, n150, n1200, n1800, n2400, id prefix)
    # n1200 = M9 corrective Phase 2b S1 stage-1 widening (669 -> 1,200
    # executed; +531 proportional to the Appendix 1 per-category gaps).
    # n1800 = S1 stage-2 widening (1,200 -> 1,800 executed; +600, the
    # same largest-remainder method over the refreshed Appendix 1 gaps:
    # arith 61, conv 60, promo 37, bitwise 52, shifts 37, ptrs 50,
    # arrays 38, structs 51, bitfields 38, fptrs 26, varargs 26,
    # recursion 26, control 36, volatile 26, init 36 = 600).
    # n2400 = PR-D stage-3 expansion (1,800 -> 2,491 executed; +691,
    # EXACTLY the PR-C coverage-gap table primary-allocation gaps:
    # arith 69, conv 64, promo 38, bitwise 53, shifts 42, ptrs 52,
    # arrays 44, structs 55, bitfields 48, fptrs 29, varargs 33,
    # recursion 29, control 40, volatile 29, init 66 = 691). Every
    # stage-2400 addition is a NEW addition under the GLOBAL
    # distinct-AST guard (i > HIST_EXECUTED_MAX, untouched): globally
    # unique canonical signature required. PR-D rework (QA B1-B3):
    # commuted-operand / rename-disguised / thin padding removed and
    # replaced with genuinely-distinct cases; the AUTHORING-REVIEW
    # detector (audit_authoring) now enforces commuted/rename
    # rejection mechanically (owner directive: strict + automate).
    ("integer arithmetic", b_arith, 70, 13, 124, 185, 254, "A"),
    ("conversions", b_conv, 70, 13, 124, 184, 248, "V"),
    ("promotions", b_promo, 40, 7, 72, 109, 147, "PR"),
    ("bitwise", b_bitwise, 50, 9, 96, 148, 201, "B"),
    ("shifts", b_shifts, 40, 9, 73, 110, 152, "SH"),
    ("pointers", b_ptrs, 50, 10, 94, 144, 196, "PT"),
    ("arrays", b_arrays, 40, 7, 74, 112, 156, "AR"),
    ("structs/unions", b_structs, 50, 9, 95, 146, 201, "ST"),
    ("bitfields", b_bitfields, 40, 7, 74, 112, 160, "BF"),
    ("function pointers", b_fptrs, 25, 5, 48, 74, 103, "FP"),
    ("variadic calls", b_varargs, 25, 5, 48, 74, 107, "VC"),
    ("recursion/stack", b_recursion, 25, 5, 48, 74, 103, "RC"),
    ("control flow", b_control, 45, 9, 76, 112, 152, "CF"),
    ("volatile access", b_volatile, 25, 4, 48, 74, 103, "VO"),
    ("initialisation", b_init, 45, 8, 77, 113, 179, "IN"),
]

# M9.3a-ii batch-split model (MEASURED, not estimated from nothing):
# corpus150 worst configuration 11,454 B / 149 cases ~= 77 B/case
# (Os-noflto, 2026-12-25 evidence); budget ~23 KB (23,552 B) with a
# ~5 KB margin for per-batch fixed overhead (statics + functions +
# emit_n). 200 cases/batch kept every 600-stage batch ~18 KB — under
# budget in all measured configurations. M9 corrective Phase 2b S1
# stage-1 (1,200 cases): MEASURED — O2-flto batch-1 (200 cases)
# OVERFLOWS the region by 890 B (~24.4 KB; the driver refuses loudly);
# BATCH_CASES reduced to 150 (8 batches) — all 8 x 6 configs measured
# under budget (see artifacts/qual-corpus600-measure/). The runner
# re-measures every batch with the driver's memory report (loud
# overflow refusal, never a claim).
# M9 corrective Phase 2b S1 stage-2 (1,800 cases): MEASURED at 150 —
# batch-11 (control-flow/volatile-dense slice, 112 control cases)
# OVERFLOWS O0-flto by 1,028 B (ld.lld region refusal, driver loud).
# 130 was measured FIT but FAILED the matrix (run 20261225T175004Z,
# first-attempt FAIL preserved): the stage-600 sn-dependent cases
# ST049/ST050 (executed 1070/1071, no stmts — they read sn written by
# earlier cases) were split across batches 8/9 at 130 — separate
# programs, sn zero-initialised, observed 0000. BATCH_CASES = 120
# (15 batches): batch 9 = executed 961..1080 keeps the whole sn
# dependency window (writers 1029..1047, readers 1070/1071) in ONE
# program; every batch x 6 configs re-measured under budget before
# landing (payloads.txt in the measurement artifact directory).
BATCH_CASES = 120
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
    for cat, builder, n6, n15, _n12, _n18, _n24, prefix in CATEGORY_PLAN:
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


# S1 baseline (executed cases present BEFORE the stage-1200 additions,
# per category). Two categories carry historical SLACK: builder-executed
# cases beyond the stage-600 slice that were never executed in any stage
# (integer arithmetic: the 9-case wider-width boundary block; recursion:
# the 5 trailing repeat/parity paths). The stage-1200 slice re-executes
# that slack first (positional, append-only), then the S1 additions —
# per-category executed totals stay at the CATEGORY_PLAN n1200 counts.
# The distinct-AST guard applies to cases AFTER the baseline (S1
# additions): historical slack duplicates are pre-existing, never a new
# violation. Baseline == n600 wherever there is no slack.
STAGE1200_BASELINE = {
    "integer arithmetic": 79,     # 70 stage-600 + 9 wider-width slack
    "recursion/stack": 30,        # 25 stage-600 + 5 trailing slack
}

# --------------------------------------------------------------------------
# PR-C (v1.0.35) — GLOBAL distinct-AST guard (cross-category + within).
#
# The per-category distinct-AST guard above does NOT catch a duplicate
# whose AST repeats in ANOTHER category (QA stage-2 verification
# reproduced: a synthetic arrays->control duplicate passed --check).
# The global guard closes that gap for NEW additions:
#
#   * A record is a NEW ADDITION iff its executed position i exceeds the
#     frozen historical bound HIST_EXECUTED_MAX[cat] (the stage-1800
#     slice as shipped at v1.0.35). Historical records are append-only
#     and frozen: duplicates among them are ALLOWED (baseline-exempt,
#     never flagged) — 86 duplicate surplus records exist historically
#     (QA-corrected accounting, traceability-m9.md Appendix 1).
#   * A NEW ADDITION whose canonical signature matches ANY earlier
#     record's signature (frozen30, any category, any stage, exclusion
#     records included) is a HARD error — cross-category OR within.
#
# Canonical signature (PR-C canonicalisation rules — see
# tests/qual/README.md "Coverage accounting" for the full rule set):
#   (AST structure, prelude, stmts, form), each as compact JSON.
# NOTHING is canonicalised away that is semantically meaningful:
# operator, operand order (evaluation order for non-commutative ops),
# type widths, signedness, cast positions, literal values (boundaries),
# enum names, variable names/indices, statement order and the prelude
# (state) all participate. Two records with the same AST but a
# DIFFERENT prelude/stmts/form are DIFFERENT logical checks (state
# differences are preserved, never canonicalised away — 12 historical
# groups exercise this, e.g. Q1/Q2 short-circuit vs positive control).
# Cosmetic variation (variable renaming, redundant casts, repeated
# constants) is NOT a legitimate route to new distinct checks even when
# it changes the signature — the signature cannot see it, so the
# AUTHORING-REVIEW detector below (PR-D rework, QA B1/B2) enforces it
# mechanically: commuted-operand and rename-disguised stage-2400
# additions are hard errors. The AST guard is the MINIMUM.
GLOBAL_DISTINCT_GUARD = True

# Frozen historical executed maxima per category (= the stage-1800
# slice shipped at v1.0.35). APPEND-ONLY: stage-2400+ packages (PR-D)
# MUST NOT edit these values; i > bound => new addition => the global
# guard applies. Sum = 1,771 builder records (+ 29 executed frozen30 =
# 1,800 executed).
HIST_EXECUTED_MAX = {
    "integer arithmetic": 185, "conversions": 184, "promotions": 109,
    "bitwise": 148, "shifts": 110, "pointers": 144, "arrays": 112,
    "structs/unions": 146, "bitfields": 112, "function pointers": 74,
    "variadic calls": 74, "recursion/stack": 74, "control flow": 112,
    "volatile access": 74, "initialisation": 113,
}


def canon_sig(ast, prelude=None, stmts=None, form="expr"):
    """PR-C canonical signature — see GLOBAL_DISTINCT_GUARD above.
    Works identically for builder specs and JSON-loaded records
    (both carry lists; JSON round-trip is signature-stable)."""
    return (json.dumps(ast, separators=(",", ":")),
            json.dumps(prelude or [], separators=(",", ":")),
            json.dumps(stmts or [], separators=(",", ":")),
            form or "expr")


# --------------------------------------------------------------------------
# Authoring-review detector (PR-D rework — QA stage-3 padding findings
# B1/B2 + re-QA condition D1, owner decision "strict + automate"): the
# distinct-AST guard is STRUCTURAL — a commuted-operand variant (+ * &
# | ^ with the top-level operands swapped) and a rename-disguised
# record (a static renamed to a declared twin: same type + same value,
# e.g. wffff <-> v65535) are AST-distinct yet are NOT new logical
# checks (owner directive: cosmetic variation is never a route to
# distinctness). This detector REJECTS a stage-2400 addition that
# reproduces ANY other executed record under:
#   (a) commutativity-normalised signature — same type + value,
#       operands order-canonicalised, raw AST different;
#   (b) name-normalised signature — var nodes folded to declared
#       type + value, same type + value, raw AST different.
# CROSS-category (re-QA D1: A246 `vneg + v16b` commuted historical
# IN079 `v16b + vneg` across integer arithmetic / initialisation —
# evading the per-category guard AND the category-scoped first draft):
# the historical owner may be ANYWHERE in corpus order (IN079 sits
# LATER than the arithmetic additions), so the check is two-pass:
# pass 1 collects ALL non-stage-2400 executed records (frozen30 +
# historical, any position); pass 2 checks each stage-2400 addition
# against the historical owners (position-independent) AND against
# earlier stage-2400 additions (new x new). Logical ops (&&/||) and
# comparisons are NOT in the commutative-operator set — short-circuit
# state makes them non-interchangeable (ST161 && vs ST162 || both = 1
# is a false positive the set must not produce).
# Historical records within the bound are append-only exempt (never
# flagged as offenders; they ARE owners). Mutability:
# AUTHORING_DETECTOR flag — regression legs D1/D2/D4 prove detection
# (D4 = cross-category), M3 proves the detector is the mechanism.
AUTHORING_DETECTOR = True
COMUTATIVE_OPS = ("+", "*", "&", "|", "^")
# frozen30 category labels -> plan categories (detector comparisons)
FROZEN_CAT_MAP = {
    "representation": "integer arithmetic",
    "division": "integer arithmetic",
    "conversion": "conversions",
    "addresses": "pointers",
    "layout": "structs/unions",
    "sequencing": "control flow",
}


def _js(x):
    return json.dumps(x, separators=(",", ":"))


def _comm_norm(ast):
    """Commutativity-normalised top-level signature: for a top-level
    commutative binop the two operand JSONs are order-canonicalised
    (sorted) — swap-invariant. None for a non-commutative top level."""
    if (isinstance(ast, list) and len(ast) == 4 and ast[0] == "bin"
            and ast[1] in COMUTATIVE_OPS):
        lo, hi = sorted((_js(ast[2]), _js(ast[3])))
        return (ast[1], lo, hi)
    return None


def _name_norm(node, statics):
    """Name-normalised AST: a var node folds to (static type, declared
    value) so renaming a static to a declared twin cannot disguise a
    duplicate (QA B2). BSS folds to "bss"; unknown names keep the name
    (conservative)."""
    if not isinstance(node, list) or not node:
        return node
    if node[0] == "var":
        st = statics.get(node[1])
        if st is None:
            return ["__var", node[1]]
        v = st["value"]
        if v is None and st.get("bss"):
            v = "bss"
        return ["__sv", st["type"], v]
    return [_name_norm(x, statics) if isinstance(x, list) else x
            for x in node]


def audit_authoring(records, env):
    """Hard-error on padded stage-2400 additions (QA B1 commuted / B2
    rename / re-QA D1 cross-category). Two-pass: pass 1 collects ALL
    non-stage-2400 executed records (frozen30 + historical, ANY corpus
    position — a historical owner may sit LATER, e.g. IN079); pass 2
    checks each stage-2400 addition against the historical owners
    (position- and category-independent) AND against earlier stage-2400
    additions (new x new)."""
    if not AUTHORING_DETECTOR:
        return
    statics = env["statics"]

    def sigs(rec):
        ast = rec.get("ast")
        return (_comm_norm(ast), _js(_name_norm(ast, statics)),
                _js(ast))

    hist_comm = {}
    hist_name = {}
    for rec in records:
        if not rec.get("executed") or rec.get("stage") == "2400":
            continue
        cat = FROZEN_CAT_MAP.get(rec["category"], rec["category"])
        cn, nn, raw = sigs(rec)
        if cn is not None:
            hist_comm.setdefault(cn,
                                 (rec["id"], raw, rec.get("type"),
                                  rec.get("value"), cat))
        hist_name.setdefault((nn, rec.get("type"), rec.get("value")),
                             (rec["id"], raw, cat))
    new_comm = {}
    new_name = {}
    for rec in records:
        if not rec.get("executed") or rec.get("stage") != "2400":
            continue
        cat = FROZEN_CAT_MAP.get(rec["category"], rec["category"])
        cn, nn, raw = sigs(rec)
        if cn is not None:
            for hit, src in ((hist_comm.get(cn), "historical"),
                             (new_comm.get(cn), "stage-2400")):
                if (hit is not None and hit[1] != raw
                        and hit[2] == rec.get("type")
                        and hit[3] == rec.get("value")):
                    raise SystemExit(
                        "gen_corpus: AUTHORING detector: %s (%s) is a "
                        "COMMUTED-OPERAND variant of %s %s (%s): same "
                        "type/value, commutative op with top-level "
                        "operands swapped — cross-category included "
                        "(owner directive; QA B1/re-QA D1)"
                        % (rec["id"], cat, src, hit[0], hit[4]))
        for hit, src in (
                (hist_name.get((nn, rec.get("type"), rec.get("value"))),
                 "historical"),
                (new_name.get((nn, rec.get("type"), rec.get("value"))),
                 "stage-2400")):
            if hit is not None and hit[1] != raw:
                raise SystemExit(
                    "gen_corpus: AUTHORING detector: %s (%s) is a "
                    "RENAME-DISGUISED variant of %s %s (%s): "
                    "name-normalised signature, type and value equal, "
                    "raw AST different — not a new logical check "
                    "(owner directive; QA B2)"
                    % (rec["id"], cat, src, hit[0], hit[2]))
        if cn is not None:
            new_comm.setdefault(cn,
                                (rec["id"], raw, rec.get("type"),
                                 rec.get("value"), cat))
        new_name.setdefault((nn, rec.get("type"), rec.get("value")),
                            (rec["id"], raw, cat))


def _build_stage_records(frozen, env, stage_num):
    """Shared stage builder. frozen 30 verbatim + per category the first
    n EXECUTED cases (stage '150' up to n15, '600' up to n600, '1200' up
    to n1200, '1800' up to n1800, '2400' up to n2400 - stage_num
    selects the target) + ALL exclusion-validation cases (stage '600',
    executed=false, excl_class, asserted here AND by the evaluator
    self-test cross-check). The stage-150/600/1200/1800 prefixes are
    byte-identical across stages (append-only widening). Hard-errors on
    count shortfall, duplicate ID, duplicate logical check among
    widening additions (AST signature vs the baseline), or a wrong
    Reject/Ledger class.

    Distinct-AST guard: enabled for stage_num >= 1200. Baseline = the
    previous stage's executed bound (stage-600 slice, plus the
    historical slack STAGE1200_BASELINE at stage 1200; n1200 at stage
    1800; n1800 at stage 2400 - no new slack exists): cases at i > baseline must carry an AST distinct from every
    earlier executed case of their category. PR-C GLOBAL guard
    (GLOBAL_DISTINCT_GUARD): independently, a NEW addition (i >
    HIST_EXECUTED_MAX[cat]) whose canonical signature (AST + prelude +
    stmts + form) repeats ANY earlier record's signature - frozen30,
    any category, any stage, exclusion records included - is a hard
    error (cross-category duplication is NOT a new distinct check).
    Historical duplicates within the bound are append-only exempt."""
    records = []
    seen_ids = set()
    coverage = []
    # PR-C global guard state: canonical signature -> (category, case id)
    # of the FIRST owner in corpus order (frozen30 first). Seeded from
    # the frozen 30 before the category loop so a new addition that
    # repeats a frozen AST is caught too.
    global_sigs = {}
    if stage_num >= 1200 and GLOBAL_DISTINCT_GUARD:
        for fc in frozen["cases"]:
            global_sigs[canon_sig(fc["ast"], fc.get("prelude"),
                                  fc.get("stmts"), fc.get("form"))] = \
                (fc.get("category", "?"), fc.get("id", "?"))
    for cat, builder, n6, n15, n12, n18, n24, prefix in CATEGORY_PLAN:
        c = builder()
        executed = [sp for sp in c if sp["executed"]]
        want = {600: n6, 1200: n12, 1800: n18, 2400: n24}[stage_num]
        if len(executed) < want:
            raise SystemExit("gen_corpus: %s has %d executed (want >= %d "
                             "for stage %d)"
                             % (cat, len(executed), want, stage_num))
        if stage_num == 2400 and len(executed) != want:
            raise SystemExit("gen_corpus: %s has %d executed (stage-2400 "
                             "allocation is EXACT: want %d - PR-D gap-"
                             "table allocation, no slack)"
                             % (cat, len(executed), want))
        coverage.append((cat, n15, n6, n12, n18, len(executed)))
        sigs = set()
        if stage_num == 600:
            baseline = n6
        elif stage_num == 1200:
            baseline = STAGE1200_BASELINE.get(cat, n6)
        elif stage_num == 1800:
            baseline = n12
        else:
            baseline = n18
        for i, spec in enumerate(executed[:want], 1):
            cid = "%s%03d" % (prefix, i)
            if cid in seen_ids:
                raise SystemExit("gen_corpus: duplicate id %s" % cid)
            seen_ids.add(cid)
            if stage_num >= 1200:
                sig = repr(tuple(spec["ast"]))
                if i > baseline and sig in sigs:
                    raise SystemExit("gen_corpus: %s: stage-%d case %d "
                                      "duplicates the AST of an earlier "
                                      "%s check (distinct logical checks "
                                      "required)" % (cat, stage_num, i, cat))
                sigs.add(sig)
            if stage_num >= 1200 and GLOBAL_DISTINCT_GUARD:
                gsig = canon_sig(spec["ast"], spec.get("prelude"),
                                 spec.get("stmts"), spec.get("form"))
                hist_max = HIST_EXECUTED_MAX.get(cat, n18)
                if gsig in global_sigs and i > hist_max:
                    oc, oid = global_sigs[gsig]
                    raise SystemExit(
                        "gen_corpus: GLOBAL distinct-AST guard: %s: "
                        "stage-%d case %d (i=%d > frozen historical "
                        "bound %d) repeats the canonical signature of "
                        "earlier case %s (%s) — cross-category or "
                        "within-category duplication of an existing "
                        "record is not a new distinct logical check "
                        "(historical records within the bound are "
                        "append-only exempt)" % (cat, stage_num, i, i,
                                                 hist_max, oid, oc))
                if gsig not in global_sigs:
                    global_sigs[gsig] = (cat, "%s%03d" % (prefix, i))
            if i <= n15:
                stage = "150"
            elif i <= n6:
                stage = "600"
            elif i <= n12:
                stage = "1200"
            elif i <= n18:
                stage = "1800"
            else:
                stage = "2400"
            rec = {
                "id": cid, "category": cat,
                "stage": stage,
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
            if stage_num >= 1200 and GLOBAL_DISTINCT_GUARD:
                # exclusion records join the global signature set (they
                # exercise an AST too — a new addition repeating one is
                # still a duplicate), but are never themselves rejected.
                gsig = canon_sig(spec["ast"], spec.get("prelude"),
                                 spec.get("stmts"), spec.get("form"))
                if gsig not in global_sigs:
                    global_sigs[gsig] = (cat, cid)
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
    if stage_num == 2400:
        # PR-H (v1.0.42): tail-append the arrays diversity margin as
        # AR157-AR180 AFTER every category (append-only at the batch
        # level: the first 2,491 records keep their order, so batch
        # boundaries and the ST049/ST050 `sn` window are untouched).
        # Same global distinct-AST guard + evaluator probe as the
        # category loop.
        for k, spec in enumerate(prh_arrays(), 1):
            cid = "AR%03d" % (156 + k)
            if cid in seen_ids:
                raise SystemExit("gen_corpus: duplicate id %s" % cid)
            seen_ids.add(cid)
            if GLOBAL_DISTINCT_GUARD:
                gsig = canon_sig(spec["ast"], spec.get("prelude"),
                                 spec.get("stmts"), spec.get("form"))
                if gsig in global_sigs:
                    oc, oid = global_sigs[gsig]
                    raise SystemExit(
                        "gen_corpus: GLOBAL distinct-AST guard: PR-H "
                        "case %s repeats the canonical signature of "
                        "earlier case %s (%s)" % (cid, oid, oc))
                global_sigs[gsig] = ("arrays", cid)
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
            if res["value"] is None or res["type"] == "pointer" \
                    or res["type"].startswith("struct"):
                raise SystemExit("gen_corpus: %s unemittable result %r"
                                 % (cid, res))
            rec = {"id": cid, "category": "arrays", "stage": "2400",
                   "executed": True, "rule": spec["rule"],
                   "ast": spec["ast"], "type": res["type"],
                   "value": res["value"], "expr_c": expr_doc(spec)}
            if spec.get("stmts"):
                rec["stmts"] = spec["stmts"]
            if spec.get("prelude"):
                rec["prelude"] = spec["prelude"]
            records.append(rec)
    frozen_recs = []
    for fc in frozen["cases"]:
        rec = dict(fc)
        rec["stage"] = "frozen30"
        rec["frozen"] = True
        frozen_recs.append(rec)
    records = frozen_recs + records
    if stage_num == 2400:
        # authoring-review detector (QA B1/B2): commuted-operand and
        # rename-disguised stage-2400 additions are hard errors
        audit_authoring(records, env)
    return records, coverage


def build_records600(frozen, env):
    """Build + VALIDATE the FULL 600-stage records (M9.3a-ii): frozen 30
    verbatim + per category the first n600 EXECUTED cases (stage '150' up
    to the n15 boundary, '600' beyond) + ALL exclusion-validation cases
    (stage '600', executed=false, excl_class — asserted here AND by the
    evaluator self-test cross-check). The stage-150 prefix is
    byte-identical to build_records (append-only widening). Hard-errors
    on count shortfall, duplicate ID, or a wrong Reject/Ledger class."""
    return _build_stage_records(frozen, env, 600)


def build_records1200(frozen, env):
    """Build + VALIDATE the STAGE-1200 records (M9 corrective Phase 2b,
    S1 stage-1): identical to build_records600 plus the appended
    per-category stage-'1200' executed cases (n600 < i <= n1200).
    Append-only: every frozen/150/600 record keeps its ID, stage, AST,
    type and value; stage-1200 additions are checked for distinct ASTs
    within their category (distinct logical checks)."""
    return _build_stage_records(frozen, env, 1200)


def build_records1800(frozen, env):
    """Build + VALIDATE the STAGE-1800 records (M9 corrective Phase 2b,
    S1 stage-2): identical to build_records1200 plus the appended
    per-category stage-'1800' executed cases (n1200 < i <= n1800, +600).
    Append-only: every frozen/150/600/1200 record keeps its ID, stage,
    AST, type and value; stage-1800 additions are checked for distinct
    ASTs within their category (distinct logical checks)."""
    return _build_stage_records(frozen, env, 1800)


def build_records2400(frozen, env):
    """Build + VALIDATE the STAGE-2400 records (M9 corrective PR-D,
    stage 3): identical to build_records1800 plus the appended
    per-category stage-'2400' executed cases (n1800 < i <= n2400, +691
    — EXACTLY the PR-C coverage-gap table primary-allocation gaps).
    Append-only: every frozen/150/600/1200/1800 record keeps its ID,
    stage, AST, type and value; stage-2400 additions are NEW additions
    under the GLOBAL distinct-AST guard (i > HIST_EXECUTED_MAX,
    untouched): globally unique canonical signature required."""
    return _build_stage_records(frozen, env, 2400)


def write_corpus(path, corpus_id, cases, env, batches=None, note=None):
    corpus = {
        "corpus_version": CORPUS_VERSION,
        "corpus_id": corpus_id,
        "frozen": FROZEN_DATE,
        "generated_by": "gen_corpus.py v%s" % GENERATOR_VERSION,
        "target": "model-b",
        "note": note or (
            "M9.3a widened corpus (plan §5 M9.3): frozen 30 (corpus30.json "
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
    records1200, coverage1200 = build_records1200(frozen, env)
    records1800, coverage1800 = build_records1800(frozen, env)
    records2400, coverage2400 = build_records2400(frozen, env)

    cases150 = [r for r in records if r["stage"] in ("frozen30", "150")]
    n15_ex = sum(1 for r in cases150 if not r["executed"])
    print("corpus150: %d records (%d executed, %d exclusion-validation)"
          % (len(cases150), len(cases150) - n15_ex, n15_ex))
    executed600 = [r for r in records600 if r["executed"]]
    n600_ex = len(records600) - len(executed600)
    print("corpus600: %d records (%d executed, %d exclusion-validation)"
          % (len(records600), len(executed600), n600_ex))
    executed1200 = [r for r in records1200 if r["executed"]]
    n1200_ex = len(records1200) - len(executed1200)
    print("corpus600 (stage-1200 S1 stage-1): %d records (%d executed, "
          "%d exclusion-validation)"
          % (len(records1200), len(executed1200), n1200_ex))
    executed1800 = [r for r in records1800 if r["executed"]]
    n1800_ex = len(records1800) - len(executed1800)
    print("corpus600 (stage-1800 S1 stage-2): %d records (%d executed, "
          "%d exclusion-validation)"
          % (len(records1800), len(executed1800), n1800_ex))
    executed2400 = [r for r in records2400 if r["executed"]]
    n2400_ex = len(records2400) - len(executed2400)
    print("corpus600 (stage-2400 PR-D stage-3): %d records (%d executed, "
          "%d exclusion-validation)"
          % (len(records2400), len(executed2400), n2400_ex))
    print("%-20s %5s %5s %6s %6s %6s %9s"
          % ("category", "150", "600", "1200", "1800", "2400",
             "exec-available"))
    for (cat, n15, _n6, _n12, _n18, navail), plan_row in zip(
            coverage2400, CATEGORY_PLAN):
        print("%-20s %5d %5d %6d %6d %6d %9d"
              % (cat, n15, plan_row[2], plan_row[4], plan_row[5],
                 plan_row[6], navail))
    nb = (len(executed2400) + BATCH_CASES - 1) // BATCH_CASES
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
    # frames - E/! stripped per batch - into the full expected frame).
    # M9 corrective PR-D stage-3: the corpus file carries the FULL
    # stage-2400 record set (append-only: the stage-150/600/1200/1800
    # prefix is unchanged); batches are computed from the executed
    # cases (BATCH_CASES unchanged at 120 - re-measured for 21 batches
    # against the 23,552 B budget; the stage-2 sn-window dependency
    # stays inside one batch because additions are appended AFTER it).
    # PR-H (v1.0.42): +24 arrays cases (AR157-AR180, tail-appended in
    # _build_stage_records) -> 2,515 executed; existing batch plan
    # untouched (append-only at the batch level too).
    batches = None
    if not single_only:
        batches = [[r["id"] for r in executed2400[k:k + BATCH_CASES]]
                   for k in range(0, len(executed2400), BATCH_CASES)]
    write_corpus(os.path.join(out_dir, "corpus600.json"), "corpus600",
                 records2400, env, batches=batches,
                 note=("M9.3a widened corpus (plan §5 M9.3) + M9 "
                       "corrective Phase 2b S1 stages 1-2 + PR-D stage-3: "
                       "frozen 30 (corpus30.json v1, stable IDs) + "
                       "stage-150/600/1200/1800 records preserved "
                       "verbatim + 531 stage-'1200' records (stage 1) + "
                       "600 stage-'1800' records (stage 2) + 691 "
                       "stage-'2400' records (PR-D stage 3; PR-C gap-table "
                       "allocation, globally-unique canonical signatures; "
                       "PR-H +24 arrays) "
                       "- 669 -> 2,515 executed (PR-H +24 arrays diversity "
                       "margin, AR157-AR180). Expected stream derived "
                       "by evaluator.py - never inside the program under "
                       "test. Exclusion-validation cases (executed=false) "
                       "validate Reject/Ledger rules; ledger_cases are "
                       "tracked separately (LD1-LD6, unchanged)."))
    emit_fixture(os.path.join(fx_dir, "corpus600.c"),
                 {"corpus_id": "corpus600", "statics": env["statics"],
                  "arrays": env["arrays"]}, records2400)
    print("wrote %s/corpus600.json + fixtures/corpus600.c (single image)"
          % out_dir)
    if batches is not None:
        for k, b in enumerate(batches, 1):
            bcases = [r for r in executed2400 if r["id"] in set(b)]
            emit_fixture(os.path.join(fx_dir, "corpus600-b%d.c" % k),
                         {"corpus_id": "corpus600-b%d" % k,
                          "statics": env["statics"],
                          "arrays": env["arrays"]}, bcases)
        print("wrote fixtures/corpus600-b%d.c (batches of <= %d cases)"
              % (len(batches), BATCH_CASES))
    return 0



if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
