#!/usr/bin/env python3
"""M9-F06 regression driver — conditional-operator type/value separation.

INDEPENDENT regression for the M9-F06 defect (evaluator.py at 4c057a1):
the `cond` node (a) EXECUTED pure unselected branches to establish
their type (rejecting well-defined programs — e.g. an unselected
division by zero), and (b) ASSUMED compatible branch types when the
unselected branch was impure (returning the selected branch's type
verbatim — no promotion, no usual arithmetic conversion).

Expected results here are derived from C99 semantics + the declared
target data model (char 8 unsigned, short/int 16, long 32, long long
64, ptr/size_t/ptrdiff_t 16) — NOT from the evaluator's assumptions
(ADR 0020 independent-oracle rule). Host C compilers were probed
(gcc/clang -std=c99 -pedantic-errors accept mixed signed/unsigned
conditionals) as a cross-check only; the pinned target behaviour is
the audit's authoritative reproduction.

Usage:
  regression-m9f06-condop-driver.py --evaluator-dir DIR [--corpus600 PATH]
                                    [--only ID[,ID...]]

Per case: TYPE and VALUE checked INDEPENDENTLY, plus final evaluator
state (side-effect counts). Case classes (accounted SEPARATELY):
  repro   — MUST mismatch at 4c057a1 (defect reproducer; the fix must
            change the outcome). At the base revision the driver
            reports the mismatch; the shell wrapper turns that into a
            PASS of the regression's discriminating-power leg.
  boundary— must PASS at BOTH revisions (behaviour the fix must not
            change: selected-branch effects, short-circuit, stage-2 `!`).
  newcap  — requires the type_of() API (absent at 4c057a1): NEW
            CAPABILITY, not a defect reproducer; reported as a NOTE at
            the base, never silently passed.
Exit: 0 = every case in the selected class matches its expectation,
1 = mismatch, 2 = usage/environment.
"""
import argparse
import copy
import importlib.util
import json
import os
import sys


def load_evaluator(path):
    spec = importlib.util.spec_from_file_location("ev_under_test", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


# ---------------------------------------------------------------------------
# Mini corpus environment (audit F06 assumptions + matrix needs)
# ---------------------------------------------------------------------------


def make_env():
    return {
        "statics": {
            "c":    {"type": "int", "value": 1},
            "c0":   {"type": "int", "value": 0},
            "zero": {"type": "int", "value": 0},
            "x":    {"type": "uint8_t", "value": 255},
            "y":    {"type": "uint8_t", "value": 0},
            "u":    {"type": "unsigned int", "value": 0},
            "s8":   {"type": "int8_t", "value": -1},
            "s8a":  {"type": "int8_t", "value": 0},
            "u16":  {"type": "uint16_t", "value": 65535},
            "i32":  {"type": "int32_t", "value": 70000},
            "i32a": {"type": "int32_t", "value": 0},
            "ia":   {"type": "int", "value": 0},
            "vp":   {"type": "pointer", "value": None},
            "cnt":  {"type": "int", "value": 0},
        },
        "arrays": {"varr": {"type": "uint16_t",
                            "values": [10, 20, 30, 40, 50, 60]}},
        "funcs": {
            "bump": {"ret": "int",
                     "body": ["assign", "cnt",
                              ["bin", "+", ["var", "cnt"],
                               ["lit", 1, "int"]]]},
            "u16fn": {"ret": "uint16_t", "body": ["lit", 777, "int"]},
        },
        "abi_facts": {}, "unions": {}, "structs": {}, "scope": [],
    }


V = lambda n: ["var", n]                       # noqa: E731
L = lambda v, t="int": ["lit", v, t]           # noqa: E731
C = lambda c, a, b: ["cond", c, a, b]          # noqa: E731
DIV0 = ["bin", "/", L(1), V("zero")]
MOD0 = ["bin", "%", L(7), V("zero")]
BADSHIFT = ["bin", "<<", ["cast", "uint16_t", L(1, "unsigned int")],
            L(16)]
PTR2 = ["addr", "varr", L(2)]
PTR0 = ["addr", "varr", L(0)]
PTR1 = ["addr", "varr", L(1)]
PTR4 = ["addr", "varr", L(4)]
NULL = ["nulllit"]
BUMP = ["call", "bump", []]

# Each case: id, class, description, ast, expectation:
#   want_type / want_value / want_state (statics that MUST hold after)
#   want_class: None | "Reject" | "Ledger"
# sizeof_bytes: expected sizeof of the result type (bytes) when set.
CASES = [
    # ---- E1/E2/E3 exact external reproductions (true AND false) ----
    dict(id="F06-01", cls="repro", sizeof=True,
         desc="E1 sizeof(c?x:(y=1)) true: promoted int (2 bytes), y untouched",
         ast=C(V("c"), V("x"), ["assign", "y", L(1)]),
         want_type="int", want_value=255, want_state={"y": 0}),
    dict(id="F06-02", cls="boundary", sizeof=True,
         desc="E1 false condition: selected assign runs (y=1), value 1",
         ast=C(V("c0"), V("x"), ["assign", "y", L(1)]),
         want_type="int", want_value=1, want_state={"y": 1}),
    dict(id="F06-03", cls="repro",
         desc="E2 (c?-1:(u=1u)) cond node: unsigned int, -1 -> 65535, u untouched",
         ast=C(V("c"), ["un", "-", L(1)], ["assign", "u",
                                           L(1, "unsigned int")]),
         want_type="unsigned int", want_value=65535, want_state={"u": 0}),
    dict(id="F06-04", cls="boundary",
         desc="E2 false condition: selected assign runs (u=1), value 1",
         ast=C(V("c0"), ["un", "-", L(1)], ["assign", "u",
                                            L(1, "unsigned int")]),
         want_type="unsigned int", want_value=1, want_state={"u": 1}),
    dict(id="F06-05", cls="repro",
         desc="E2 (c?-1:(u=1u)) < 0: 65535 < 0 false -> 0",
         ast=["bin", "<", C(V("c"), ["un", "-", L(1)],
                            ["assign", "u", L(1, "unsigned int")]), L(0)],
         want_type="int", want_value=0, want_state={"u": 0}),
    dict(id="F06-06", cls="repro",
         desc="E3 c?7:(1/zero) true: unselected div-by-zero NOT reached -> 7",
         ast=C(V("c"), L(7), DIV0),
         want_type="int", want_value=7, want_state={"zero": 0}),
    dict(id="F06-07", cls="boundary",
         desc="E3 false condition: div-by-zero IS selected -> UB reached -> Reject",
         ast=C(V("c0"), L(7), DIV0),
         want_type=None, want_value=None, want_class="Reject",
         want_state={"zero": 0}),
    dict(id="F06-08", cls="repro",
         desc="unselected remainder-by-zero NOT reached -> 5",
         ast=C(V("c"), L(5), MOD0),
         want_type="int", want_value=5, want_state={"zero": 0}),
    dict(id="F06-09", cls="repro",
         desc="unselected invalid shift count (16 at 16-bit) NOT reached; "
              "int vs promoted-unsigned-int branch -> unsigned int, 7",
         ast=C(V("c"), L(7), BADSHIFT),
         want_type="unsigned int", want_value=7, want_state={}),
    dict(id="F06-10", cls="repro",
         desc="nested: unselected inner branch holds div-by-zero -> outer 9",
         ast=C(V("c"), L(9), C(V("c0"), DIV0, L(3))),
         want_type="int", want_value=9, want_state={"zero": 0}),
    dict(id="F06-11", cls="boundary",
         desc="nested pure mixed types: inner unsigned int, outer unsigned int -> 2",
         ast=C(V("c"), C(V("c0"), L(1), L(2, "unsigned int")),
               L(3, "unsigned int")),
         want_type="unsigned int", want_value=2, want_state={}),
    # ---- equal rank signed/unsigned ----
    dict(id="F06-12", cls="boundary",
         desc="equal rank s/u pure: unsigned int wins, -1 -> 65535",
         ast=C(V("c"), L(-1), L(1, "unsigned int")),
         want_type="unsigned int", want_value=65535, want_state={}),
    dict(id="F06-13", cls="boundary",
         desc="equal rank s/u false: selected 1u -> 1",
         ast=C(V("c0"), L(-1), L(1, "unsigned int")),
         want_type="unsigned int", want_value=1, want_state={}),
    # ---- uint16_t vs signed int ----
    dict(id="F06-14", cls="boundary",
         desc="u16 vs int pure: unsigned int (promotion), 65535",
         ast=C(V("c"), V("u16"), L(1)),
         want_type="unsigned int", want_value=65535, want_state={}),
    dict(id="F06-15", cls="repro",
         desc="u16 vs int with IMPURE unselected: promotion + conversion still apply",
         ast=C(V("c"), V("u16"), ["assign", "ia", L(1)]),
         want_type="unsigned int", want_value=65535, want_state={"ia": 0}),
    # ---- different rank ----
    dict(id="F06-16", cls="repro",
         desc="int vs long (impure unselected): long wins, value 5",
         ast=C(V("c"), L(5), ["assign", "i32a", L(7)]),
         want_type="long", want_value=5, want_state={"i32a": 0}),
    # ---- uint8_t / int8_t promotions ----
    dict(id="F06-17", cls="repro",
         desc="u8 vs s8 with IMPURE unselected: both promote to int, 255",
         ast=C(V("c"), V("x"), ["assign", "s8a", L(3)]),
         want_type="int", want_value=255, want_state={"s8a": 0}),
    # ---- 16-bit and 32-bit arithmetic ----
    dict(id="F06-18", cls="boundary",
         desc="32-bit: long vs long -> long, 70000",
         ast=C(V("c"), V("i32"), ["cast", "int32_t", L(-5)]),
         want_type="long", want_value=70000, want_state={}),
    # ---- selected / unselected assignment expressions ----
    dict(id="F06-19", cls="boundary",
         desc="SELECTED assign executes: y=9, value 9 (promoted int)",
         ast=C(V("c"), ["assign", "y", L(9)], L(0)),
         want_type="int", want_value=9, want_state={"y": 9}),
    dict(id="F06-20", cls="boundary",
         desc="UNSELECTED assign skipped: y stays 0, value 5",
         ast=C(V("c"), L(5), ["assign", "y", L(1)]),
         want_type="int", want_value=5, want_state={"y": 0}),
    # ---- calls with observable effects ----
    dict(id="F06-21", cls="boundary",
         desc="UNSELECTED call skipped: cnt stays 0, value 5",
         ast=C(V("c"), L(5), BUMP),
         want_type="int", want_value=5, want_state={"cnt": 0}),
    dict(id="F06-22", cls="boundary",
         desc="SELECTED call runs: cnt 1; cond value = bump's return (1)",
         ast=C(V("c0"), L(5), BUMP),
         want_type="int", want_value=1, want_state={"cnt": 1}),
    dict(id="F06-23", cls="repro",
         desc="call return type participates: int vs u16fn -> unsigned int, 5",
         ast=C(V("c"), L(5), ["call", "u16fn", []]),
         want_type="unsigned int", want_value=5, want_state={}),
    # ---- nested logical AND/OR + negation inside cond ----
    dict(id="F06-24", cls="boundary",
         desc="&& short-circuit inside SELECTED branch: cnt 0, value 0",
         ast=C(V("c"), ["bin", "&&", L(0), BUMP], L(2)),
         want_type="int", want_value=0, want_state={"cnt": 0}),
    dict(id="F06-25", cls="boundary",
         desc="&& nonzero left inside SELECTED branch: bump runs, value 1",
         ast=C(V("c"), ["bin", "&&", L(1), BUMP], L(2)),
         want_type="int", want_value=1, want_state={"cnt": 1}),
    dict(id="F06-26", cls="boundary",
         desc="|| short-circuit inside SELECTED branch: cnt 0, value 1",
         ast=C(V("c0"), BUMP, ["bin", "||", L(1), BUMP]),
         want_type="int", want_value=1, want_state={"cnt": 0}),
    dict(id="F06-27", cls="boundary",
         desc="! inside cond (stage-2 fix effective): !0 = 1, y untouched",
         ast=C(V("c"), ["un", "!", L(0)], ["assign", "y", L(1)]),
         want_type="int", want_value=1, want_state={"y": 0}),
    # ---- conditional inside comparisons ----
    dict(id="F06-28", cls="boundary",
         desc="cond == 255 -> 1 (promoted operand comparison)",
         ast=["bin", "==", C(V("c"), V("x"), L(0)), L(255)],
         want_type="int", want_value=1, want_state={}),
    # ---- pointer operands (declared supported subset) ----
    dict(id="F06-29", cls="repro",
         desc="pointer vs null, selected ptr: value preserved (no conversion)",
         ast=C(V("c"), PTR2, NULL),
         want_type="pointer", want_value=["ptr", "varr", 2], want_state={}),
    dict(id="F06-30", cls="repro",
         desc="pointer vs null, selected null: None preserved",
         ast=C(V("c0"), PTR0, NULL),
         want_type="pointer", want_value=None, want_state={}),
    dict(id="F06-31", cls="repro",
         desc="compatible pointers: selected ptr preserved",
         ast=C(V("c"), PTR1, PTR4),
         want_type="pointer", want_value=["ptr", "varr", 1], want_state={}),
    # ---- incompatible / unsupported -> explicit diagnostics ----
    dict(id="F06-32", cls="repro",
         desc="pointer vs int: explicit Reject (base SILENTLY typed it pointer)",
         ast=C(V("c"), L(1), PTR0),
         want_type=None, want_value=None, want_class="Reject", want_state={}),
    dict(id="F06-33", cls="repro",
         desc="struct vs int: explicit Reject (base crashed on str rank)",
         ast=C(V("c"), ["structval", "struct_P", {"a": 1}], L(1)),
         want_type=None, want_value=None, want_class="Reject", want_state={}),
    dict(id="F06-34", cls="boundary",
         desc="runtime-callee callfp: Reject (never guessed)",
         ast=C(V("c"), ["callfp", V("vp"), []], L(1)),
         want_type=None, want_value=None, want_class="Reject", want_state={}),
    # ---- new-capability: pure type analysis (no type_of at 4c057a1) ----
    dict(id="F06-35", cls="newcap", stub_eval=True,
         desc="type_of does NOT mutate env / produce side effects",
         ast=None, type_probe=["assign", "y", L(5)],
         want_type="int", want_state={"y": 0, "cnt": 0}),
    dict(id="F06-36", cls="newcap", stub_eval=True,
         desc="type_of succeeds while eval_expr is stubbed to raise",
         ast=None, type_probe=C(V("c"), V("x"), ["assign", "y", L(1)]),
         want_type="int", want_state={"y": 0}),
    dict(id="F06-37", cls="newcap", stub_eval=True,
         desc="type_of rejects unsupported constructs explicitly",
         ast=None, type_probe_rejects=[["break"], ["bogus"],
                                       ["callfp", V("vp"), []]],
         want_class="Reject"),
    # ---- stage-2 `!` corpus cases (CF077-CF080) re-run ----
    dict(id="F06-38", cls="boundary", corpus600=["CF077", "CF078",
                                                 "CF079", "CF080"],
         desc="stage-2 `!` corpus cases CF077-CF080 still correct"),
    # ---- M9-F11/PR-H: promote-only N3 variant detectors. C99 6.3.1.1:
    # int8_t and uint8_t BOTH promote to int (16-bit int represents
    # every 8-bit value), so the conditional result type is int and
    # the selected value is taken unconverted. A mutant that skips
    # promote() but keeps the represents_all_of fallback returns
    # unsigned char (value 255 for -1) — detected here.
    dict(id="F06-39", cls="boundary",
         desc="cond(1,(int8_t)-1,(uint8_t)200): both promote to int -> -1",
         ast=C(V("c"), ["cast", "int8_t", L(-1)],
               ["cast", "uint8_t", L(200)]),
         want_type="int", want_value=-1, want_state={}),
    dict(id="F06-40", cls="boundary",
         desc="cond(0,(int8_t)-1,(uint8_t)200): else branch -> int 200",
         ast=C(V("c0"), ["cast", "int8_t", L(-1)],
               ["cast", "uint8_t", L(200)]),
         want_type="int", want_value=200, want_state={}),
    dict(id="F06-41", cls="boundary",
         desc="cond(1,(uint8_t)200,(int8_t)-1): then branch -> int 200",
         ast=C(V("c"), ["cast", "uint8_t", L(200)],
               ["cast", "int8_t", L(-1)]),
         want_type="int", want_value=200, want_state={}),
    dict(id="F06-42", cls="boundary",
         desc="cond(0,(uint8_t)200,(int8_t)-1): else branch -> int -1",
         ast=C(V("c0"), ["cast", "uint8_t", L(200)],
               ["cast", "int8_t", L(-1)]),
         want_type="int", want_value=-1, want_state={}),
    dict(id="F06-43", cls="boundary",
         desc="cond(1,(int8_t)-128,(uint8_t)255): extremes -> int -128",
         ast=C(V("c"), ["cast", "int8_t", L(-128)],
               ["cast", "uint8_t", L(255)]),
         want_type="int", want_value=-128, want_state={}),
    dict(id="F06-44", cls="boundary",
         desc="cond(0,(int8_t)127,(uint8_t)128): extremes -> int 128",
         ast=C(V("c0"), ["cast", "int8_t", L(127)],
               ["cast", "uint8_t", L(128)]),
         want_type="int", want_value=128, want_state={}),
]


def run_case(mod, case, corpus600):
    """Evaluate one case; returns (report_dict)."""
    rep = {"id": case["id"], "cls": case["cls"], "desc": case["desc"]}
    checks = {}

    if case.get("corpus600"):
        # stage-2 `!` cases: evaluate through the corpus env, compare
        # against the RECORDED type/value (independent corpus record).
        mism = []
        for cid in case["corpus600"]:
            rec = next((c for c in corpus600["cases"] if c["id"] == cid),
                       None)
            if rec is None:
                mism.append("%s: not in corpus600" % cid)
                continue
            try:
                res = mod.eval_case(rec, corpus600)
                got = (res["type"], res["value"])
            except Exception as ex:                    # noqa: BLE001
                got = (type(ex).__name__, str(ex))
            want = (rec["type"], rec["value"])
            if got != want:
                mism.append("%s: got %r want %r" % (cid, got, want))
        rep["checks"] = {"corpus": not mism}
        rep["mismatches"] = mism
        rep["verdict"] = "PASS" if not mism else "FAIL"
        return rep

    env = make_env()

    def _norm(v):
        """Normalise internal tuples (ptr/struct) to lists for JSON
        comparison — pointer values are (object, offset) pairs, never
        host addresses."""
        if isinstance(v, tuple):
            return [_norm(x) for x in v]
        if isinstance(v, list):
            return [_norm(x) for x in v]
        return v

    # Separation guard: while type analysis runs, eval_expr is stubbed
    # to RAISE — a type-analysis path that evaluates (or mutates) fails
    # loudly (mutation-detection counterpart in the shell wrapper).
    stubbed = None
    if case.get("stub_eval") and hasattr(mod, "type_of"):
        def _raiser(e, _env):
            raise AssertionError("eval_expr called during type analysis")
        stubbed = mod.eval_expr
        mod.eval_expr = _raiser
    try:
        if case.get("type_probe"):
            if not hasattr(mod, "type_of"):
                return None            # newcap: API absent at base
            t = mod.type_of(tuple(case["type_probe"]), env)
            got_type = t.name if hasattr(t, "name") else str(t)
            got_value = None
            cls_name = None
        elif case.get("type_probe_rejects"):
            if not hasattr(mod, "type_of"):
                return None
            got_type = None
            got_value = None
            cls_name = None
            for probe in case["type_probe_rejects"]:
                try:
                    mod.type_of(tuple(probe), env)
                    cls_name = "NO-REJECT"
                    break
                except mod.Reject:
                    continue
                except Exception:                      # noqa: BLE001
                    cls_name = "WRONG-EXC"
                    break
            rep["checks"] = {"reject": cls_name is None}
            if cls_name is not None:
                rep["mismatches"] = ["type_of did not Reject cleanly: %s"
                                     % cls_name]
                rep["verdict"] = "FAIL"
            else:
                rep["verdict"] = "PASS"
            return rep
        else:
            t, v = mod.eval_expr(tuple(case["ast"]), env)
            got_type = t.name if hasattr(t, "name") else str(t)
            got_value = _norm(v)
            cls_name = None
    except Exception as ex:                            # noqa: BLE001
        # Reject / Ledger / unexpected crash: a crash at the base is a
        # mismatch (recorded as ERROR), never a silent pass.
        got_type = None
        got_value = None
        cls_name = type(ex).__name__
        rep["exception"] = str(ex)
    finally:
        if stubbed is not None:
            mod.eval_expr = stubbed

    want_class = case.get("want_class")
    checks["class"] = (cls_name == want_class) if want_class else \
        (cls_name is None)
    checks["type"] = (got_type == case.get("want_type"))
    checks["value"] = (got_value == case.get("want_value"))
    state_ok = True
    for k, want in case.get("want_state", {}).items():
        got = env["statics"][k]["value"]
        if got != want:
            state_ok = False
            rep.setdefault("state_mismatch", {})[k] = [got, want]
    checks["state"] = state_ok
    if case.get("sizeof"):
        # sizeof of the result type: bytes = width // 8 (target 16-bit
        # int -> 2; a uint8_t-typed result would give 1).
        want_sz = 2
        got_sz = None
        try:
            got_sz = (mod.ty(got_type).width // 8
                      if got_type and cls_name is None else None)
        except KeyError:
            got_sz = None
        checks["sizeof_bytes"] = (got_sz == want_sz)
        rep["sizeof"] = {"got": got_sz, "want": want_sz}
    rep["checks"] = checks
    rep["got"] = {"type": got_type, "value": got_value,
                  "class": cls_name}
    rep["want"] = {"type": case.get("want_type"),
                   "value": case.get("want_value"), "class": want_class}
    bad = [k for k, ok in checks.items() if not ok]
    rep["failed_checks"] = bad
    rep["verdict"] = "PASS" if not bad else "FAIL"
    return rep


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--evaluator-dir", required=True)
    ap.add_argument("--corpus600", default=None)
    ap.add_argument("--only", default=None)
    args = ap.parse_args(argv)

    ev_path = os.path.join(args.evaluator_dir, "evaluator.py")
    if not os.access(ev_path, os.R_OK):
        print("DRIVER: UNAVAILABLE evaluator %s" % ev_path, file=sys.stderr)
        return 2
    mod = load_evaluator(ev_path)

    corpus600 = {"cases": []}
    if args.corpus600:
        with open(args.corpus600) as fh:
            corpus600 = json.load(fh)

    only = set(args.only.split(",")) if args.only else None
    counts = {"PASS": 0, "FAIL": 0, "NOTE": 0}
    for case in CASES:
        if only and case["id"] not in only:
            continue
        rep = run_case(mod, case, corpus600)
        if rep is None:
            counts["NOTE"] += 1
            print("NOTE %s [%s] %s — type_of API absent at this "
                  "revision (new capability, NOT a defect reproducer)"
                  % (case["id"], case["cls"], case["desc"]),
                  file=sys.stderr)
            continue
        counts[rep["verdict"]] += 1
        print(json.dumps({"case": rep}, sort_keys=True))
    print(json.dumps({"summary": counts}, sort_keys=True),
          file=sys.stderr)
    return 0 if counts["FAIL"] == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
