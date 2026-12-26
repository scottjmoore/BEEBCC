#!/usr/bin/env python3
"""BeebCC PR-C — coverage accounting: dual counts + per-category allocation.

OWNER DIRECTIVE (2026-12-26, Part 4, definitive): the S1 target is
**2,400 DISTINCT LOGICAL QUALIFICATION CHECKS** — NOT 2,400 executed
records. Executed records and distinct checks are NEVER conflated:

  * EXECUTED RECORDS  — corpus records with executed=true (a record may
    be executed once per category it is listed in; the same AST in two
    categories is TWO records, ONE distinct check).
  * DISTINCT CHECKS   — unique signature count. Two figures, both
    reported, neither optional:
      - unique AST signatures (AST-only): the CONSERVATIVE MINIMUM and
        the owner-directive baseline (1,714 at stage-1800).
      - canonical unique (AST + prelude + stmts + form): the
        state-sensitive refinement (1,726 at stage-1800). State
        differences are meaningful checks, never canonicalised away
        (12 historical groups, e.g. Q1/Q2 short-circuit vs positive
        control). Canonicalisation rules: gen_corpus.py
        GLOBAL_DISTINCT_GUARD + tests/qual/README.md.

COUNTING POLICY (multi-category cases):
  * A check counts ONCE toward the global distinct requirement — the
    unique-signature count is by construction surplus-free.
  * PER-CATEGORY ALLOCATION uses a single PRIMARY category: the
    category of the FIRST record carrying the signature in corpus
    order (frozen30 first, then plan order). Secondary memberships
    are DISCLOSED, never allocated.
  * An expression is NEVER counted twice toward the global distinct
    requirement (the unique count enforces this structurally).

The five historical representation cases (R1-R5, M9.2 type-width rule)
sit OUTSIDE the 15-category plan table: their contribution is reported
SEPARATELY (they are included in the global 1,714 total per the
owner-directive framing 2,400 - 1,714 = 686 remaining).

Usage:
  coverage-account.py [--corpus PATH] [--json]
Default corpus: tests/qual/corpus600.json (the stage-1800 record set).
--json emits the machine-readable account (regression pinning).
Exit: 0 = accounted, 2 = usage/IO error.
"""

import json
import os
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))

# plan §5 M9.3 category table (lines ~293-310): goal per category.
PLAN_GOALS = [
    ("integer arithmetic", 250),
    ("conversions", 250),
    ("promotions", 150),
    ("bitwise", 200),
    ("shifts", 150),
    ("pointers", 200),
    ("arrays", 150),
    ("structs/unions", 200),
    ("bitfields", 150),
    ("function pointers", 100),
    ("variadic calls", 100),
    ("recursion/stack", 100),
    ("control flow", 150),
    ("volatile access", 100),
    ("initialisation", 150),
]
S1_TARGET = 2400

# frozen-30 raw categories mapped onto the plan table (traceability-m9.md
# Appendix 1 mapping). "representation" stays OUTSIDE the plan table.
FROZEN_MAP = {
    "representation": "representation",
    "promotions": "promotions",
    "conversion": "conversions",
    "division": "integer arithmetic",
    "shifts": "shifts",
    "sequencing": "control flow",
    "addresses": "pointers",
    "layout": "structs/unions",
}


def plan_cat(rec):
    return FROZEN_MAP.get(rec["category"], rec["category"])


def sig_ast(rec):
    """AST-only signature (structural JSON; injective on corpus ASTs)."""
    return json.dumps(rec["ast"], separators=(",", ":"))


def sig_canon(rec):
    """Canonical signature: AST + state (prelude, stmts, form)."""
    return (sig_ast(rec),
            json.dumps(rec.get("prelude", []), separators=(",", ":")),
            json.dumps(rec.get("stmts", []), separators=(",", ":")),
            rec.get("form", "expr"))


def account(cases):
    ex = [r for r in cases if r["executed"]]
    order = {r["id"]: i for i, r in enumerate(cases)}

    by_ast = defaultdict(list)
    by_canon = defaultdict(list)
    for r in ex:
        by_ast[sig_ast(r)].append(r)
        by_canon[sig_canon(r)].append(r)

    # primary owner per AST signature: first in corpus order
    primary = {}
    for s, rs in by_ast.items():
        first = sorted(rs, key=lambda r: order[r["id"]])[0]
        primary[s] = plan_cat(first)

    # duplicate surplus decomposition (documented rule): for each
    # multi-record AST group, every record after the first (corpus
    # order) is attributed CROSS if its plan category differs from the
    # group owner's, else WITHIN. Sums to the total surplus.
    cross = within = 0
    for s, rs in by_ast.items():
        if len(rs) < 2:
            continue
        ordered = sorted(rs, key=lambda r: order[r["id"]])
        owner = plan_cat(ordered[0])
        for r in ordered[1:]:
            if plan_cat(r) != owner:
                cross += 1
            else:
                within += 1

    per = {}
    for cat, goal in PLAN_GOALS:
        rs_any = set()
        for s, rs in by_ast.items():
            if any(plan_cat(r) == cat for r in rs):
                rs_any.add(s)
        per[cat] = {
            "goal": goal,
            "executed_records": sum(1 for r in ex if plan_cat(r) == cat),
            "unique_ast_any": len(rs_any),
            "primary_assigned": sum(1 for s in by_ast if primary[s] == cat),
            "secondary_memberships": sum(
                1 for s, rs in by_ast.items()
                if len(rs) > 1
                and any(plan_cat(r) == cat for r in rs)
                and primary[s] != cat),
            "gap": goal - sum(1 for s in by_ast if primary[s] == cat),
        }

    # semantic-duplicate inspection: same (plan cat, type, value, rule),
    # DISTINCT ASTs — AST uniqueness is the MINIMUM, not proof of
    # semantic diversity. These groups are disclosed, not hidden.
    sem = defaultdict(set)
    for r in ex:
        sem[(plan_cat(r), r["type"], r["value"], r["rule"])].add(sig_ast(r))
    sem_groups = {k: sorted(v) for k, v in sem.items() if len(v) > 1}

    rep_recs = [r for r in ex if plan_cat(r) == "representation"]

    return {
        "corpus_records": len(cases),
        "executed_records": len(ex),
        "executed_plan_categories": sum(
            1 for r in ex if plan_cat(r) != "representation"),
        "representation_records": len(rep_recs),
        "unique_ast": len(by_ast),
        "unique_ast_plan": sum(1 for s in by_ast
                               if any(plan_cat(r) != "representation"
                                      for r in by_ast[s])),
        "unique_canon": len(by_canon),
        "canon_surplus": len(ex) - len(by_canon),
        "duplicate_surplus": len(ex) - len(by_ast),
        "surplus_cross": cross,
        "surplus_within": within,
        "remaining_to_target": S1_TARGET - len(by_ast),
        "remaining_primary_allocation_gap":
            sum(v["gap"] for v in per.values()),
        "per_category": per,
        "semantic_dup_groups": len(sem_groups),
        "semantic_dup_detail": [
            {"category": k[0], "type": k[1], "value": k[2],
             "rule": k[3], "ast_sigs": v}
            for k, v in sorted(sem_groups.items(), key=lambda kv: kv[0])],
    }


def main(argv):
    corpus = os.path.join(HERE, "corpus600.json")
    as_json = False
    i = 0
    while i < len(argv):
        if argv[i] == "--corpus":
            if i + 1 >= len(argv):
                raise SystemExit("coverage-account: --corpus needs a path")
            corpus = argv[i + 1]
            i += 2
            continue
        if argv[i] == "--json":
            as_json = True
            i += 1
            continue
        raise SystemExit("coverage-account: unknown argument %r" % argv[i])
    try:
        with open(corpus) as fh:
            cases = json.load(fh)["cases"]
    except (IOError, OSError, KeyError, ValueError) as exc:
        print("coverage-account: UNAVAILABLE: %s" % exc, file=sys.stderr)
        return 2
    acct = account(cases)
    if as_json:
        print(json.dumps(acct, indent=1, sort_keys=True))
        return 0

    print("coverage-account: %s (%d records)" % (corpus, acct["corpus_records"]))
    print("GLOBAL dual counts (never conflated):")
    print("  executed records:            %5d  (plan categories %d + "
          "representation %d)" % (acct["executed_records"],
                                  acct["executed_plan_categories"],
                                  acct["representation_records"]))
    print("  unique AST signatures:       %5d  (owner-directive baseline: "
          "DISTINCT logical checks, conservative MINIMUM)"
          % acct["unique_ast"])
    print("  canonical unique (AST+state):%5d  (state-sensitive refinement; "
          "canonical surplus %d)" % (acct["unique_canon"],
                                     acct["canon_surplus"]))
    print("  duplicate surplus:           %5d  = %d cross-category + "
          "%d within-category (mapped-category, corpus-order owner rule)"
          % (acct["duplicate_surplus"], acct["surplus_cross"],
             acct["surplus_within"]))
    rem = acct["remaining_to_target"]
    rem = acct["remaining_to_target"]
    if rem <= 0:
        print("  S1 target: %d DISTINCT logical checks -> FLOOR MET: "
              "shortfall 0, surplus +%d (primary-allocation gaps sum to "
              "%d; a negative gap is SURPLUS coverage — goals are minima)"
              % (S1_TARGET, -rem,
                 acct["remaining_primary_allocation_gap"]))
    else:
        print("  S1 target: %d DISTINCT logical checks -> REMAINING "
              "SHORTFALL %d (primary-allocation gaps sum to %d)"
              % (S1_TARGET, rem, acct["remaining_primary_allocation_gap"]))
    print("")
    print("%-22s %5s %8s %8s %8s %6s %5s"
          % ("category", "goal", "records", "unique*", "primary",
             "2ndry", "gap"))
    for cat, _goal in PLAN_GOALS:
        v = acct["per_category"][cat]
        print("%-22s %5d %8d %8d %8d %6d %5d"
              % (cat, v["goal"], v["executed_records"], v["unique_ast_any"],
                 v["primary_assigned"], v["secondary_memberships"], v["gap"]))
    print("* unique = distinct AST signatures touching the category "
          "(secondary memberships included); gap uses PRIMARY allocation "
          "only (counting policy: one primary category per check). "
          "Only POSITIVE gaps are shortfalls; a NEGATIVE gap is surplus "
          "coverage (goals are minima).")
    print("")
    print("REPRESENTATION (separate contribution — M9.2 type-width rule, "
          "outside the 15-category plan table):")
    print("  %d records / %d unique ASTs (R1-R5). Included in the global "
          "%d total; NOT allocated in the plan table."
          % (acct["representation_records"], acct["representation_records"],
             acct["unique_ast"]))
    print("")
    print("SEMANTIC-DUPLICATE INSPECTION (AST uniqueness is the MINIMUM, "
          "not proof of diversity):")
    print("  %d group(s) share (category, type, value, rule) across "
          "DISTINCT ASTs — disclosed, not hidden:"
          % acct["semantic_dup_groups"])
    for g in acct["semantic_dup_detail"]:
        print("  %s: %s = %s — %s" % (g["category"], g["type"], g["value"],
                                      g["rule"][:72]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))