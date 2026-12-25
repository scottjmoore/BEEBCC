#!/usr/bin/env python3
"""M9-F08 regression driver — shift RHS evaluated EXACTLY ONCE.

INDEPENDENT regression for the M9-F08 defect (evaluator.py at 46b288c and
earlier — PRE-EXISTING, NOT an F06 regression): the bin branch evaluated a
shift's RIGHT operand TWICE (once for type/value, once for the shift
count). C99 6.5.7 evaluates the RHS exactly once, so an impure RHS fired
its side effects twice and the second read could see a mutated env (wrong
count).

Expected results are derived from C99 semantics + the declared target data
model (char 8 unsigned, short/int 16, long 32, long long 64, ptr/size_t/
ptrdiff_t 16) — NOT from the evaluator's assumptions (ADR 0020
independent-oracle rule).

Usage:
  regression-m9f08-shift-rhs-driver.py --evaluator-dir DIR [--only ID,...]

Per case: TYPE, VALUE and final evaluator state (side-effect counters)
checked INDEPENDENTLY. Case classes (accounted SEPARATELY):
  repro    — MUST mismatch at 46b288c (defect reproducers: impure RHS;
             the fix must change the outcome — effect count and/or value).
  boundary — must PASS at BOTH revisions (pure RHS across the boundary
             set: constants, variables, uint8/int8 promotion, 16/32-bit,
             shift-by-0, wider RHS, nested pure RHS, and the recorded
             exclusions — Reject/Ledger as recorded; behaviour the fix
             must not change).
Exit: 0 = every case in the selected class matches its expectation,
1 = mismatch, 2 = usage/environment.
"""
import argparse
import importlib.util
import json
import os
import sys


def load_evaluator(path):
    spec = importlib.util.spec_from_file_location("ev_under_test", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def make_env():
    return {
        "statics": {
            "ia":  {"type": "int", "value": 0},
            "cnt": {"type": "int", "value": 0},
            "u16": {"type": "uint16_t", "value": 65535},
        },
        "arrays": {},
        "funcs": {
            # bump: cnt = cnt + 1; returns cnt (the assign result)
            "bump": {"ret": "int",
                     "body": ["assign", "cnt",
                              ["bin", "+", ["var", "cnt"],
                               ["lit", 1, "int"]]]},
        },
        "abi_facts": {}, "unions": {}, "structs": {}, "scope": [],
    }


V = lambda n: ["var", n]                       # noqa: E731
L = lambda v, t="int": ["lit", v, t]           # noqa: E731
INC_IA = ["assign", "ia", ["bin", "+", V("ia"), L(1)]]
BUMP = ["call", "bump", []]

# Each case: id, class, description, ast, expectation:
#   want_type / want_value / want_state (statics that MUST hold after)
#   want_class: None | "Reject" | "Ledger"
CASES = [
    # ---- repro: impure RHS — side effect must fire EXACTLY ONCE ----
    dict(id="F08-R1", cls="repro",
         desc="QA probe 1 << (ia+=1, 2): C ia==1 (once), count 2, value 4; "
              "base gives ia=2",
         ast=["bin", "<<", L(1), ["comma", INC_IA, L(2)]],
         want_type="int", want_value=4, want_state={"ia": 1}),
    dict(id="F08-R2", cls="repro",
         desc="1 << (ia+=1, ia): C effect once (ia==1), count read AFTER "
              "mutation = 1, value 2; base reads the mutated env twice "
              "(ia=2, value 4)",
         ast=["bin", "<<", L(1), ["comma", INC_IA, V("ia")]],
         want_type="int", want_value=2, want_state={"ia": 1}),
    dict(id="F08-R3", cls="repro",
         desc="2 << bump(): C effect once (cnt==1), count 1, value 4; "
              "base gives cnt=2, value 8",
         ast=["bin", "<<", L(2), BUMP],
         want_type="int", want_value=4, want_state={"cnt": 1}),
    dict(id="F08-R4", cls="repro",
         desc="8 >> (ia+=1, 2): C effect once (ia==1), value 2; base "
              "gives ia=2",
         ast=["bin", ">>", L(8), ["comma", INC_IA, L(2)]],
         want_type="int", want_value=2, want_state={"ia": 1}),
    dict(id="F08-R5", cls="repro",
         desc="(1 << 4) >> (ia+=1, 2): C effect once (ia==1), 16>>2 = 4; "
              "base gives ia=2",
         ast=["bin", ">>", ["bin", "<<", L(1), L(4)],
              ["comma", INC_IA, L(2)]],
         want_type="int", want_value=4, want_state={"ia": 1}),
    dict(id="F08-R6", cls="repro",
         desc="ia << (ia+=1, 1): LHS read first (0); C effect once "
              "(ia==1), value 0; base gives ia=2",
         ast=["bin", "<<", V("ia"), ["comma", INC_IA, L(1)]],
         want_type="int", want_value=0, want_state={"ia": 1}),
    # ---- boundary: PURE RHS — values/types the fix must not change ----
    dict(id="F08-B1", cls="boundary",
         desc="constant count: 1 << 3 = 8 (int)",
         ast=["bin", "<<", L(1), L(3)],
         want_type="int", want_value=8, want_state={}),
    dict(id="F08-B2", cls="boundary",
         desc="variable count: u16 (65535) >> 8 = 255 (promoted "
              "unsigned int)",
         ast=["bin", ">>", V("u16"), L(8)],
         want_type="unsigned int", want_value=255, want_state={}),
    dict(id="F08-B3", cls="boundary",
         desc="uint8_t promotion: (uint8_t)200 << 1 = 400 (int)",
         ast=["bin", "<<", ["cast", "uint8_t", L(200)], L(1)],
         want_type="int", want_value=400, want_state={}),
    dict(id="F08-B4", cls="boundary",
         desc="int8_t promotion: (int8_t)3 << 2 = 12 (int)",
         ast=["bin", "<<", ["cast", "int8_t", L(3)], L(2)],
         want_type="int", want_value=12, want_state={}),
    dict(id="F08-B5", cls="boundary",
         desc="16-bit unsigned >>: (unsigned int)65535 >> 1 = 32767",
         ast=["bin", ">>", ["cast", "unsigned int", L(65535,
                                               "unsigned int")], L(1)],
         want_type="unsigned int", want_value=32767, want_state={}),
    dict(id="F08-B6", cls="boundary",
         desc="16-bit unsigned <<: (unsigned int)1 << 15 = 32768",
         ast=["bin", "<<", ["cast", "unsigned int", L(1, "unsigned int")],
              L(15)],
         want_type="unsigned int", want_value=32768, want_state={}),
    dict(id="F08-B7", cls="boundary",
         desc="32-bit: (uint32_t)1 << 31 = 2147483648 (unsigned long)",
         ast=["bin", "<<", ["cast", "uint32_t", L(1, "unsigned int")],
              L(31)],
         want_type="unsigned long", want_value=2147483648, want_state={}),
    dict(id="F08-B8", cls="boundary",
         desc="32-bit signed >>: (int32_t)70000 >> 8 = 273 (long)",
         ast=["bin", ">>", ["cast", "int32_t", L(70000)], L(8)],
         want_type="long", want_value=273, want_state={}),
    dict(id="F08-B9", cls="boundary",
         desc="shift-by-0 <<: 5 << 0 = 5",
         ast=["bin", "<<", L(5), L(0)],
         want_type="int", want_value=5, want_state={}),
    dict(id="F08-B10", cls="boundary",
         desc="shift-by-0 >>: 5 >> 0 = 5",
         ast=["bin", ">>", L(5), L(0)],
         want_type="int", want_value=5, want_state={}),
    dict(id="F08-B11", cls="boundary",
         desc="wider RHS: (uint8_t)3 << (uint32_t)2 = 12 — result type is "
              "the PROMOTED LHS (int), RHS type irrelevant to the result",
         ast=["bin", "<<", ["cast", "uint8_t", L(3)],
              ["cast", "uint32_t", L(2, "unsigned int")]],
         want_type="int", want_value=12, want_state={}),
    dict(id="F08-B12", cls="boundary",
         desc="nested pure RHS: 1 << (2 + 1) = 8",
         ast=["bin", "<<", L(1), ["bin", "+", L(2), L(1)]],
         want_type="int", want_value=8, want_state={}),
    dict(id="F08-B13", cls="boundary",
         desc="nested pure RHS: 256 >> ((1 << 2) - 2) = 64",
         ast=["bin", ">>", L(256),
              ["bin", "-", ["bin", "<<", L(1), L(2)], L(2)]],
         want_type="int", want_value=64, want_state={}),
    # ---- boundary: recorded exclusions (Reject/Ledger as recorded) ----
    dict(id="F08-B14", cls="boundary",
         desc="large count: 1 << 16 at 16-bit -> Reject (count >= width)",
         ast=["bin", "<<", L(1), L(16)],
         want_type=None, want_value=None, want_class="Reject",
         want_state={}),
    dict(id="F08-B15", cls="boundary",
         desc="large count: (uint32_t)1 << 32 -> Reject (count >= 32)",
         ast=["bin", "<<", ["cast", "uint32_t", L(1, "unsigned int")],
              L(32)],
         want_type=None, want_value=None, want_class="Reject",
         want_state={}),
    dict(id="F08-B16", cls="boundary",
         desc="negative signed >>: (int8_t)-1 >> 1 -> Ledger "
              "(impl-defined, LD2)",
         ast=["bin", ">>", ["cast", "int8_t", L(-1)], L(1)],
         want_type=None, want_value=None, want_class="Ledger",
         want_state={}),
    dict(id="F08-B17", cls="boundary",
         desc="negative signed <<: (int8_t)-1 << 1 -> Reject (undefined)",
         ast=["bin", "<<", ["cast", "int8_t", L(-1)], L(1)],
         want_type=None, want_value=None, want_class="Reject",
         want_state={}),
]


def run_case(mod, case):
    """Evaluate one case; returns a report dict."""
    rep = {"id": case["id"], "cls": case["cls"], "desc": case["desc"]}
    env = make_env()
    try:
        t, v = mod.eval_expr(tuple(case["ast"]), env)
        got_type = t.name if hasattr(t, "name") else str(t)
        got_value = v
        cls_name = None
    except Exception as ex:                    # noqa: BLE001
        # Reject / Ledger / unexpected crash: a crash is a mismatch
        # (recorded as the exception class), never a silent pass.
        got_type = None
        got_value = None
        cls_name = type(ex).__name__
        rep["exception"] = str(ex)

    want_class = case.get("want_class")
    checks = {"class": (cls_name == want_class) if want_class
              else (cls_name is None)}
    checks["type"] = (got_type == case.get("want_type"))
    checks["value"] = (got_value == case.get("want_value"))
    state_ok = True
    for k, want in case.get("want_state", {}).items():
        got = env["statics"][k]["value"]
        if got != want:
            state_ok = False
            rep.setdefault("state_mismatch", {})[k] = [got, want]
    checks["state"] = state_ok
    rep["checks"] = checks
    rep["got"] = {"type": got_type, "value": got_value, "class": cls_name}
    rep["want"] = {"type": case.get("want_type"),
                   "value": case.get("want_value"), "class": want_class}
    bad = [k for k, ok in checks.items() if not ok]
    rep["failed_checks"] = bad
    rep["verdict"] = "PASS" if not bad else "FAIL"
    return rep


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--evaluator-dir", required=True)
    ap.add_argument("--only", default=None)
    args = ap.parse_args(argv)

    ev_path = os.path.join(args.evaluator_dir, "evaluator.py")
    if not os.access(ev_path, os.R_OK):
        print("DRIVER: UNAVAILABLE evaluator %s" % ev_path, file=sys.stderr)
        return 2
    mod = load_evaluator(ev_path)

    only = set(args.only.split(",")) if args.only else None
    counts = {"PASS": 0, "FAIL": 0}
    for case in CASES:
        if only and case["id"] not in only:
            continue
        rep = run_case(mod, case)
        counts[rep["verdict"]] += 1
        print(json.dumps(rep, sort_keys=True))
    print(json.dumps({"summary": counts}, sort_keys=True), file=sys.stderr)
    return 0 if counts["FAIL"] == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))