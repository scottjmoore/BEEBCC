#!/bin/sh
# REG-COVERAGE-ACCOUNTING — PR-C regression (coverage-accounting
# enforcement; NO F-number assigned — mechanism PR, not an audit finding).
#
# Defect (QA stage-2 verification, reproduced at 36fd5ec / v1.0.35):
# the distinct-AST guard in gen_corpus.py is PER-CATEGORY ONLY — a
# synthetic cross-category duplicate injected as a NEW addition (i >
# frozen historical bound) PASSES the stage-1800 builder (--check green)
# while inflating executed records without adding a distinct logical
# check. Owner directive Part 4: the S1 target is 2,400 DISTINCT
# LOGICAL CHECKS; executed records and distinct checks are never
# conflated. Evidence: build/qual-regression/prc-evidence/
# (base-repro-36fd5ec.txt + after-fix-repro.txt).
#
# First-principles expectation (plan §5 M9.3 "Count a case once";
# ADR 0020 rules 2/4/6): a NEW addition (executed position i beyond the
# frozen HIST_EXECUTED_MAX bound) must carry a canonical signature
# (AST + prelude + stmts + form) distinct from EVERY earlier record —
# frozen30, any category, any stage. Historical duplicates within the
# bound are append-only exempt (never flagged). State differences are
# MEANINGFUL: same AST + different prelude/stmts/form is a DIFFERENT
# check and must NOT be rejected.
#
# Battery (15 legs). EXPECTED AT BASE 36fd5ec: N1, M1, M2 FAIL by
# design (no global guard / no flag / no canonical sig); every other
# leg passes at base AND at the fix (controls). At the fix ALL pass.
# PR-D rework (QA stage-3 padding finding, owner decision "strict +
# automate") adds 3 legs: D1/D2 FAIL at base 62adfed by design (no
# authoring detector existed — the padded stage-2400 corpus was
# accepted); M3 fails at base (no detector flag to mutate). At the
# fix (detector in gen_corpus.py) ALL pass. Re-QA condition D1 adds
# D4 (CROSS-category commuted injection): FAILS at base 151b668 by
# design (category-scoped detector accepted the A246/IN079 class);
# passes with the two-pass cross-category extension. 15 legs at the
# fix.
#   G1  shipped corpus --check OK (no guard false positives)
#   G2  coverage-account.py pins the stage-2400 dual counts
#       (2,491 executed / 2,405 unique AST / 2,417 canonical / 86
#       surplus = 57 cross + 29 within / remaining -5 = FLOOR MET /
#       gap table all-zero)
#   C1  determinism: 2x --out byte-identical + shipped corpus/
#       fixtures unchanged (append-only stable identities)
#   N1  NEW cross-category duplicate (i > bound) -> GLOBAL GUARD REJECTS
#       [test-first core: FAILS at base — builder succeeds]
#   N2  NEW within-category duplicate (i > bound) -> rejected (the
#       per-category guard still holds — control)
#   N3  historical duplicate WITHIN the bound -> allowed (append-only)
#   N4  genuinely-new AST beyond the bound -> accepted (no false pos.)
#   N5  same AST beyond the bound + DIFFERENT prelude -> accepted
#       (state differences preserved, never canonicalised away)
#   M1  MUTATION: guard disabled (GLOBAL_DISTINCT_GUARD=False) -> N1's
#       injection no longer rejected => the detector IS the guard
#       [fails at base: flag does not exist]
#   M2  MUTATION: canonical sig replaced by AST-only -> N5's state
#       variant IS rejected => the guard is state-sensitive by design
#       [fails at base: no guard]
#   C2  accounting regression: a duplicate record appended to a COPY of
#       the corpus (stage "2400", other category) -> coverage-account
#       reports it (executed 1801 / unique 1714 / surplus 87 / cross
#       58) — an accounting regression cannot slip through silently
#   D1  NEW commuted-operand stage-2400 injection (QA B1 class) ->
#       AUTHORING detector REJECTS (COMMUTED-OPERAND) [fails at base
#       62adfed: no detector]
#   D2  NEW rename-disguised stage-2400 injection (QA B2 class: static
#       renamed to declared twin) -> AUTHORING detector REJECTS
#       (RENAME-DISGUISED) [fails at base: no detector]
#   D4  NEW CROSS-category commuted injection (re-QA D1: a stage-2400
#       arith addition commuting a historical initialisation record —
#       the A246/IN079 class) -> extended detector REJECTS
#       [fails at base 151b668: category-scoped detector accepted]
#   M3  MUTATION: AUTHORING_DETECTOR=False -> D1's injection passes =>
#       the detector IS the mechanism [fails at base: no flag]
#
# Usage: regression-coverage-accounting.sh
# Exit: 0 = expectations met, 1 = regression violated, 2 = usage,
#       3 = environment unavailable.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
[ -f "$QUAL/gen_corpus.py" ] && [ -f "$QUAL/coverage-account.py" ] \
    && [ -f "$QUAL/corpus600.json" ] || {
    echo "REG-COVERAGE-ACCOUNTING: UNAVAILABLE (inputs missing)" >&2
    exit 3; }

W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-covacct"
mkdir -p "$W" || exit 2

PASS=0; FAIL=0; LEGS=""
leg() {
    name="$1"; shift
    if "$@" > "$W/$name.log" 2>&1; then
        echo "LEG $name: PASS"
        PASS=$((PASS + 1)); LEGS="$LEGS $name:PASS"
    else
        echo "LEG $name: FAIL (log: $W/$name.log)"
        FAIL=$((FAIL + 1)); LEGS="$LEGS $name:FAIL"
    fi
}

# ---- shared injection helper -------------------------------------------
cat > "$W/inj.py" <<'PYEOF'
"""Shared injection helpers (in-memory only; the shipped corpus is
never touched). Patches CATEGORY_PLAN + the control-flow builder in a
fresh gen_corpus import per leg (subprocess isolation)."""
import copy, json, sys

def setup(qual):
    sys.path.insert(0, qual)
    import gen_corpus as G
    frozen = json.load(open(G.FROZEN_JSON))
    env = G.merge_env(frozen)
    return G, frozen, env

def _rows(G):
    return [tuple(r) for r in G.CATEGORY_PLAN]

def patch_cf_n1800(G, n=113):
    G.CATEGORY_PLAN = [
        (r[0], r[1], r[2], r[3], r[4], n if r[0] == "control flow" else r[5],
         r[6], r[7]) for r in _rows(G)]

def _wrap_cf(G, mutate):
    """mutate(executed_list, excluded_list) -> new full list."""
    orig = None
    for r in _rows(G):
        if r[0] == "control flow":
            orig = r[1]
    def wrapped():
        c = orig()
        ex = [sp for sp in c if sp["executed"]]
        rest = [sp for sp in c if not sp["executed"]]
        return list(mutate(ex, rest)) + rest
    G.CATEGORY_PLAN = [
        (r[0], wrapped if r[0] == "control flow" else r[1],
         r[2], r[3], r[4], r[5], r[6], r[7]) for r in _rows(G)]

def append_spec(G, spec):
    def mut(ex, rest):
        return ex + [spec]
    _wrap_cf(G, mut)

def wrap_cat(G, cat, mutate):
    """mutate(executed_list, excluded_list) -> new full list, for any
    category (PR-D rework detector legs D1/D2/M3)."""
    orig = None
    for r in _rows(G):
        if r[0] == cat:
            orig = r[1]
    def wrapped():
        c = orig()
        ex = [sp for sp in c if sp["executed"]]
        rest = [sp for sp in c if not sp["executed"]]
        return list(mutate(ex, rest)) + rest
    G.CATEGORY_PLAN = [
        (r[0], wrapped if r[0] == cat else r[1],
         r[2], r[3], r[4], r[5], r[6], r[7]) for r in _rows(G)]

def insert_spec(G, spec, pos):
    def mut(ex, rest):
        ex.insert(pos - 1, spec)
        return ex
    _wrap_cf(G, mut)

def arith_first():
    return [sp for sp in _ARITH_CACHE if sp["executed"]][0]

_ARITH_CACHE = None

def prime(G):
    global _ARITH_CACHE
    _ARITH_CACHE = G.b_arith()
PYEOF

# ---- G1: shipped corpus --check -----------------------------------------
cat > "$W/g1.py" <<'PYEOF'
import subprocess, sys
rc = subprocess.call([sys.executable, sys.argv[1] + "/gen_corpus.py",
                      "--check"])
sys.exit(rc)
PYEOF
leg G1 python3 "$W/g1.py" "$QUAL"

# ---- G2: accounting pins -------------------------------------------------
cat > "$W/g2.py" <<'PYEOF'
import json, subprocess, sys
QUAL = sys.argv[1]
out = subprocess.check_output(
    [sys.executable, QUAL + "/coverage-account.py", "--json"])
d = json.loads(out)
# PR-H (v1.0.42): +24 arrays diversity cases (AR157-AR180) -> executed
# 2515, unique_ast 2429 (>= 2400 floor with margin), arrays primary
# overshoot 174 vs goal 150 (gap -24; goals are minima).
assert d["executed_records"] == 2515, d["executed_records"]
assert d["executed_plan_categories"] == 2510
assert d["representation_records"] == 5
assert d["unique_ast"] == 2429, d["unique_ast"]
assert d["unique_canon"] == 2441, d["unique_canon"]
assert d["canon_surplus"] == 74
assert d["duplicate_surplus"] == 86, d["duplicate_surplus"]
assert d["surplus_cross"] == 57 and d["surplus_within"] == 29
assert d["remaining_to_target"] == -29       # FLOOR MET (2429 >= 2400)
assert d["remaining_primary_allocation_gap"] == -24   # arrays overshoot
assert d["semantic_dup_groups"] == 2
pc = d["per_category"]
assert {k: v["gap"] for k, v in pc.items() if v["gap"]} == \
    {"arrays": -24}, {k: v["gap"] for k, v in pc.items() if v["gap"]}
assert pc["arrays"]["primary_assigned"] == 174
assert pc["bitfields"]["primary_assigned"] == 150
assert pc["variadic calls"]["primary_assigned"] == 100
assert pc["initialisation"]["primary_assigned"] == 150
assert pc["initialisation"]["secondary_memberships"] == 28
assert sum(v["primary_assigned"] for v in pc.values()) == 2424
assert sum(v["gap"] for v in pc.values()) == -24
print("G2 pins OK")
PYEOF
leg G2 python3 "$W/g2.py" "$QUAL"

# ---- D5: presentation distinguishes shortfall from surplus (D-4, PR-K)
cat > "$W/d5.py" <<'PYEOF'
import subprocess, sys
QUAL = sys.argv[1]
out = subprocess.check_output(
    [sys.executable, QUAL + "/coverage-account.py"]).decode()
# floor met -> explicit shortfall/surplus wording; the ambiguous
# "remaining >= -29" form must not read a surplus as a shortfall
# (D-4: negative gaps are surplus coverage, goals are minima)
assert "FLOOR MET" in out, out[:400]
assert "shortfall 0" in out and "surplus +29" in out
assert "remaining >=" not in out
assert "NEGATIVE gap is surplus" in out
print("D5 display pins OK")
PYEOF
leg D5 python3 "$W/d5.py" "$QUAL"

# ---- C1: determinism + append-only stable identities --------------------
cat > "$W/c1.sh" <<'SHEOF'
set -u
W="$1"; QUAL="$2"
D1="$W/det1"; D2="$W/det2"
mkdir -p "$D1" "$D2"
PYTHONDONTWRITEBYTECODE=1 python3 "$QUAL/gen_corpus.py" --out "$D1" >/dev/null
PYTHONDONTWRITEBYTECODE=1 python3 "$QUAL/gen_corpus.py" --out "$D2" >/dev/null
diff -r "$D1" "$D2" || { echo "2x --out NOT byte-identical"; exit 1; }
cmp "$QUAL/corpus150.json" "$D1/corpus150.json" || { echo "corpus150 drift"; exit 1; }
cmp "$QUAL/corpus600.json" "$D1/corpus600.json" || { echo "corpus600 drift"; exit 1; }
for f in corpus150.c corpus600.c corpus600-b1.c corpus600-b2.c \
         corpus600-b3.c corpus600-b4.c corpus600-b5.c corpus600-b6.c \
         corpus600-b7.c corpus600-b8.c corpus600-b9.c corpus600-b10.c \
         corpus600-b11.c corpus600-b12.c corpus600-b13.c corpus600-b14.c \
         corpus600-b15.c corpus600-b16.c corpus600-b17.c corpus600-b18.c \
         corpus600-b19.c corpus600-b20.c corpus600-b21.c; do
    cmp "$QUAL/fixtures/$f" "$D1/fixtures/$f" || { echo "fixture $f drift"; exit 1; }
done
echo "C1 determinism + append-only OK"
SHEOF
leg C1 sh "$W/c1.sh" "$W" "$QUAL"

# ---- N1: NEW cross-category duplicate -> global guard rejects ------------
cat > "$W/n1.py" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[2])
import inj
G, frozen, env = inj.setup(sys.argv[1])
inj.prime(G)
dup = inj.copy.deepcopy(inj.arith_first())   # cross-category: arith -> control flow
inj.patch_cf_n1800(G, 113)
inj.insert_spec(G, dup, 113)
try:
    G._build_stage_records(frozen, env, 1800)
except SystemExit as e:
    msg = str(e)
    assert "GLOBAL distinct-AST guard" in msg, msg
    assert "integer arithmetic" in msg, msg   # owner disclosed
    print("N1 OK:", msg.splitlines()[0][:120])
    sys.exit(0)
print("N1 VIOLATED: builder accepted a NEW cross-category duplicate")
sys.exit(1)
PYEOF
leg N1 python3 "$W/n1.py" "$QUAL" "$W"

# ---- N2: NEW within-category duplicate -> per-category guard holds -------
cat > "$W/n2.py" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[2])
import inj
G, frozen, env = inj.setup(sys.argv[1])
cf = [sp for sp in G.b_control() if sp["executed"]]
dup = inj.copy.deepcopy(cf[0])               # within control flow
inj.patch_cf_n1800(G, 113)
inj.insert_spec(G, dup, 113)
try:
    G._build_stage_records(frozen, env, 1800)
except SystemExit as e:
    msg = str(e)
    assert "control flow" in msg and "duplicates" in msg, msg
    print("N2 OK (per-category guard holds):", msg.splitlines()[0][:120])
    sys.exit(0)
print("N2 VIOLATED: within-category duplicate accepted")
sys.exit(1)
PYEOF
leg N2 python3 "$W/n2.py" "$QUAL" "$W"

# ---- N3: historical duplicate WITHIN the bound -> append-only exempt -----
cat > "$W/n3.py" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[2])
import inj
G, frozen, env = inj.setup(sys.argv[1])
inj.prime(G)
dup = inj.copy.deepcopy(inj.arith_first())   # i=100 <= HIST bound 112
inj.patch_cf_n1800(G, 113)
inj.insert_spec(G, dup, 100)
records, _ = G._build_stage_records(frozen, env, 1800)
cf = [r for r in records if r["category"] == "control flow" and r["executed"]]
assert len(cf) == 113, len(cf)
print("N3 OK: historical-range duplicate allowed (append-only exempt)")
PYEOF
leg N3 python3 "$W/n3.py" "$QUAL" "$W"

# ---- N4: genuinely-new AST beyond the bound -> accepted ------------------
cat > "$W/n4.py" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[2])
import inj
G, frozen, env = inj.setup(sys.argv[1])
inj.prime(G)
new = inj.copy.deepcopy(inj.arith_first())
new["ast"] = ["bin", "+", ["lit", 777, "int"], ["lit", 1, "int"]]
new["rule"] = "regression synthetic: genuinely-new AST beyond the bound"
inj.patch_cf_n1800(G, 113)
inj.insert_spec(G, new, 113)
records, _ = G._build_stage_records(frozen, env, 1800)
cf = [r for r in records if r["category"] == "control flow" and r["executed"]]
assert len(cf) == 113 and cf[-1]["value"] == 778, cf[-1]
print("N4 OK: new distinct AST accepted, value =", cf[-1]["value"])
PYEOF
leg N4 python3 "$W/n4.py" "$QUAL" "$W"

# ---- N5: same AST + DIFFERENT prelude -> accepted (state preserved) ------
cat > "$W/n5.py" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[2])
import inj
G, frozen, env = inj.setup(sys.argv[1])
inj.prime(G)
v = inj.copy.deepcopy(inj.arith_first())
v["prelude"] = [["assign", "vside", ["lit", 9, "int"]]]   # state differs
v["rule"] = "regression synthetic: same AST, different state"
inj.patch_cf_n1800(G, 113)
inj.insert_spec(G, v, 113)
records, _ = G._build_stage_records(frozen, env, 1800)
print("N5 OK: state variant accepted (canonical sig preserves state)")
PYEOF
leg N5 python3 "$W/n5.py" "$QUAL" "$W"

# ---- M1: MUTATION guard disabled -> N1 detection disappears --------------
cat > "$W/m1.py" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[2])
import inj
G, frozen, env = inj.setup(sys.argv[1])
if not hasattr(G, "GLOBAL_DISTINCT_GUARD"):
    print("M1 VIOLATED (at base): no guard flag to mutate")
    sys.exit(1)
G.GLOBAL_DISTINCT_GUARD = False               # inject the mutation
inj.prime(G)
dup = inj.copy.deepcopy(inj.arith_first())
inj.patch_cf_n1800(G, 113)
inj.insert_spec(G, dup, 113)
try:
    G._build_stage_records(frozen, env, 1800)
except SystemExit as e:
    print("M1 VIOLATED: guard off yet still rejected:", str(e)[:80])
    sys.exit(1)
print("M1 OK: with the guard disabled the duplicate passes => the "
      "detector IS the global guard")
PYEOF
leg M1 python3 "$W/m1.py" "$QUAL" "$W"

# ---- M2: MUTATION canonical->AST-only -> N5 variant rejected -------------
cat > "$W/m2.py" <<'PYEOF'
import json, sys
sys.path.insert(0, sys.argv[2])
import inj
G, frozen, env = inj.setup(sys.argv[1])
if not hasattr(G, "canon_sig"):
    print("M2 VIOLATED (at base): no canonical sig to mutate")
    sys.exit(1)
# mutation: AST-only signature (state canonicalised away)
G.canon_sig = lambda ast, prelude=None, stmts=None, form="expr": \
    (json.dumps(ast, separators=(",", ":")), "", "", "expr")
inj.prime(G)
v = inj.copy.deepcopy(inj.arith_first())
v["prelude"] = [["assign", "vside", ["lit", 9, "int"]]]
inj.patch_cf_n1800(G, 113)
inj.insert_spec(G, v, 113)
try:
    G._build_stage_records(frozen, env, 1800)
except SystemExit as e:
    assert "GLOBAL distinct-AST guard" in str(e)
    print("M2 OK: AST-only mutation rejects the state variant => the "
          "shipped guard is state-sensitive by design")
    sys.exit(0)
print("M2 VIOLATED: AST-only mutation still accepted the state variant "
      "(guard not state-sensitive?)")
sys.exit(1)
PYEOF
leg M2 python3 "$W/m2.py" "$QUAL" "$W"

# ---- D1: commuted-operand injection -> AUTHORING detector rejects --------
cat > "$W/d1.py" <<'PYEOF'
import json, sys
sys.path.insert(0, sys.argv[2])
import inj
G, frozen, env = inj.setup(sys.argv[1])
COMM = ("+", "*", "&", "|", "^")
def js(x):
    return json.dumps(x, separators=(",", ":"))
bw = [sp for sp in G.b_bitwise() if sp["executed"]]
seen = set(js(sp["ast"]) for sp in bw)
hist = sw = None
for sp in bw[:148]:                      # within the HIST bound
    a = sp["ast"]
    if (isinstance(a, list) and len(a) == 4 and a[0] == "bin"
            and a[1] in COMM and js(a[2]) != js(a[3])):
        cand = ["bin", a[1], a[3], a[2]]   # the commuted variant
        if js(cand) not in seen:
            hist, sw = sp, cand
            break
assert hist is not None, "no suitable historical bitwise spec"
injv = inj.copy.deepcopy(hist)
injv["ast"] = sw
injv["rule"] = "regression synthetic: commuted-operand injection (QA B1)"
# replace the FIRST stage-2400 bitwise slot (count stays EXACT)
inj.wrap_cat(G, "bitwise",
             lambda ex, rest: [injv if i == 148 else sp
                               for i, sp in enumerate(ex)] + rest)
try:
    G._build_stage_records(frozen, env, 2400)
except SystemExit as e:
    msg = str(e)
    assert "AUTHORING detector" in msg and "COMMUTED-OPERAND" in msg, msg
    print("D1 OK:", msg.splitlines()[0][:120])
    sys.exit(0)
print("D1 VIOLATED: detector accepted a commuted-operand injection")
sys.exit(1)
PYEOF
leg D1 python3 "$W/d1.py" "$QUAL" "$W"

# ---- D2: rename-disguised injection -> AUTHORING detector rejects --------
cat > "$W/d2.py" <<'PYEOF'
import json, sys
sys.path.insert(0, sys.argv[2])
import inj
G, frozen, env = inj.setup(sys.argv[1])
def js(x):
    return json.dumps(x, separators=(",", ":"))
def uses(node, name):
    if isinstance(node, list):
        return any(uses(x, name) for x in node)
    return node == name
def rename(node):
    if isinstance(node, list):
        return [rename(x) for x in node]
    return "v65535" if node == "wffff" else node
ar = [sp for sp in G.b_arith() if sp["executed"]]
seen = set(js(sp["ast"]) for sp in ar)
hist = ren = None
for sp in ar[:185]:                      # within the HIST bound
    if uses(sp["ast"], "wffff"):
        cand = rename(sp["ast"])         # wffff -> declared twin v65535
        if js(cand) not in seen:
            hist, ren = sp, cand
            break
assert hist is not None, "no suitable wffff-using historical arith spec"
injv = inj.copy.deepcopy(hist)
injv["ast"] = ren
injv["rule"] = "regression synthetic: rename-disguised injection (QA B2)"
# replace the FIRST stage-2400 arith slot (count stays EXACT)
inj.wrap_cat(G, "integer arithmetic",
             lambda ex, rest: [injv if i == 185 else sp
                               for i, sp in enumerate(ex)] + rest)
try:
    G._build_stage_records(frozen, env, 2400)
except SystemExit as e:
    msg = str(e)
    assert "AUTHORING detector" in msg and "RENAME-DISGUISED" in msg, msg
    print("D2 OK:", msg.splitlines()[0][:120])
    sys.exit(0)
print("D2 VIOLATED: detector accepted a rename-disguised injection")
sys.exit(1)
PYEOF
leg D2 python3 "$W/d2.py" "$QUAL" "$W"

# ---- D4: CROSS-category commuted injection -> detector rejects ------------
cat > "$W/d4.py" <<'PYEOF'
import json, sys
sys.path.insert(0, sys.argv[2])
import inj
G, frozen, env = inj.setup(sys.argv[1])
COMM = ("+", "*", "&", "|", "^")
def js(x):
    return json.dumps(x, separators=(",", ":"))
# historical INITIALISATION spec with a top-level commutative op
# (IN079-class: v16b + vneg — the A246/IN079 re-QA D1 pattern)
ini = [sp for sp in G.b_init() if sp["executed"]]
seen = set(js(sp["ast"]) for sp in ini)
hist = sw = None
for sp in ini[:113]:
    a = sp["ast"]
    if (isinstance(a, list) and len(a) == 4 and a[0] == "bin"
            and a[1] in COMM and js(a[2]) != js(a[3])):
        cand = ["bin", a[1], a[3], a[2]]
        if js(cand) not in seen:
            hist, sw = sp, cand
            break
assert hist is not None, "no suitable historical init spec"
hid = None
injv = inj.copy.deepcopy(hist)
injv["ast"] = sw
injv["rule"] = ("regression synthetic: CROSS-category commuted "
                "injection (re-QA D1: init -> arith)")
# inject as the FIRST stage-2400 ARITH slot (count stays EXACT):
# an arith addition commuting a historical initialisation record
inj.wrap_cat(G, "integer arithmetic",
             lambda ex, rest: [injv if i == 185 else sp
                               for i, sp in enumerate(ex)] + rest)
try:
    G._build_stage_records(frozen, env, 2400)
except SystemExit as e:
    msg = str(e)
    assert "AUTHORING detector" in msg and "COMMUTED-OPERAND" in msg, msg
    print("D4 OK:", msg.splitlines()[0][:130])
    sys.exit(0)
print("D4 VIOLATED: detector accepted a CROSS-category commuted "
      "injection")
sys.exit(1)
PYEOF
leg D4 python3 "$W/d4.py" "$QUAL" "$W"

# ---- M3: MUTATION detector disabled -> D1 injection passes ---------------
cat > "$W/m3.py" <<'PYEOF'
import json, sys
sys.path.insert(0, sys.argv[2])
import inj
G, frozen, env = inj.setup(sys.argv[1])
if not hasattr(G, "AUTHORING_DETECTOR"):
    print("M3 VIOLATED (at base): no detector flag to mutate")
    sys.exit(1)
COMM = ("+", "*", "&", "|", "^")
def js(x):
    return json.dumps(x, separators=(",", ":"))
bw = [sp for sp in G.b_bitwise() if sp["executed"]]
seen = set(js(sp["ast"]) for sp in bw)
hist = sw = None
for sp in bw[:148]:
    a = sp["ast"]
    if (isinstance(a, list) and len(a) == 4 and a[0] == "bin"
            and a[1] in COMM and js(a[2]) != js(a[3])):
        cand = ["bin", a[1], a[3], a[2]]
        if js(cand) not in seen:
            hist, sw = sp, cand
            break
assert hist is not None
injv = inj.copy.deepcopy(hist)
injv["ast"] = sw
injv["rule"] = "regression synthetic: commuted injection, detector OFF"
inj.wrap_cat(G, "bitwise",
             lambda ex, rest: [injv if i == 148 else sp
                               for i, sp in enumerate(ex)] + rest)
G.AUTHORING_DETECTOR = False             # inject the mutation
try:
    G._build_stage_records(frozen, env, 2400)
except SystemExit as e:
    print("M3 VIOLATED: detector off yet still rejected:", str(e)[:80])
    sys.exit(1)
print("M3 OK: with the detector disabled the commuted injection passes "
      "=> the detector IS the mechanism")
PYEOF
leg M3 python3 "$W/m3.py" "$QUAL" "$W"

# ---- C2: accounting detects an introduced duplicate ----------------------
cat > "$W/c2.py" <<'PYEOF'
import json, subprocess, sys
sys.path.insert(0, sys.argv[2])
QUAL, W = sys.argv[1], sys.argv[2]
cases = json.load(open(QUAL + "/corpus600.json"))["cases"]
src = next(r for r in cases if r["id"] == "A001" and r["executed"])
dup = dict(src)
dup.update(id="CF999", category="control flow", stage="2400")
cases.append(dup)
tampered = W + "/corpus-tampered.json"
json.dump({"cases": cases}, open(tampered, "w"))
import importlib.util
spec = importlib.util.spec_from_file_location(
    "covacct", QUAL + "/coverage-account.py")
ca = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ca)
d = ca.account(cases)
assert d["executed_records"] == 2516, d["executed_records"]
assert d["unique_ast"] == 2429, d["unique_ast"]          # unchanged
assert d["duplicate_surplus"] == 87, d["duplicate_surplus"]
assert d["surplus_cross"] == 58, d["surplus_cross"]
assert d["unique_canon"] == 2441                         # unchanged
rc = subprocess.call([sys.executable, QUAL + "/coverage-account.py",
                      "--corpus", tampered],
                     stdout=open(W + "/c2-cli.log", "w"))
assert rc == 0, rc                                       # stage "2400" safe
print("C2 OK: introduced duplicate accounted (surplus 87, cross 58); "
      "CLI handles stage 2400")
PYEOF
leg C2 python3 "$W/c2.py" "$QUAL" "$W"

echo "REG-COVERAGE-ACCOUNTING: $PASS passed, $FAIL failed ($LEGS )"
echo "workdir: $W"
[ "$FAIL" -eq 0 ] || exit 1
exit 0