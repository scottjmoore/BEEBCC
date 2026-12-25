#!/bin/sh
# REG-M9F06-CONDOP — M9-F06 regression (HIGH, M9 corrective PR-A;
# ADR 0020 test-first defect correction):
# the evaluator `cond` node COUPLED type to value — it EXECUTED pure
# unselected branches to establish their type (rejecting well-defined
# programs: unselected div-by-zero / invalid shift / remainder) and
# ASSUMED compatible branch types when the unselected branch was impure
# (selected branch type returned verbatim — no promotion, no usual
# arithmetic conversion, no destination conversion).
#
# External audit reproductions at 4c057a1 (pinned compiler O0 AND O2,
# normal completion — compiler NOT implicated; independent expected
# results hand-derived from C99 + the declared target model):
#   E1 sizeof(c ? x : (y = 1))        correct 2 (promoted int, 2 bytes)
#                                     at 4c057a1: 1 (uint8_t verbatim)
#   E2 (c ? -1 : (u = 1u)) < 0        correct 0 (unsigned int wins,
#                                     -1 -> 65535)
#                                     at 4c057a1: 1 (int -1 verbatim)
#   E3 c ? 7 : (1 / zero)             correct 7 (unselected branch is
#                                     NEVER evaluated — no UB reached)
#                                     at 4c057a1: Reject (executed it)
#
# Fix (evaluator v2.2): PURE type analysis type_of() + cond_common_type()
# (C99 6.5.15: promotions + usual arithmetic conversions; pointer/null
# subset; fail-closed Reject — never guessed); condition evaluated
# EXACTLY ONCE; ONLY the selected branch executed; selected value
# converted to the established common type. Type/value/effects separated.
#
# Legs (accounted SEPARATELY — repeated legs are not new coverage):
#   F  fixed tree   — ALL 38 cases must PASS (type+value+state checks)
#   O  base 4c057a1 — discriminating power: the 16 `repro` cases MUST
#                     mismatch there; the 19 `boundary` cases MUST still
#                     PASS (behaviour the fix must not change); the 3
#                     `newcap` cases are NOTEs (type_of API absent at
#                     base — new capability, NOT defect reproducers)
#   T  tamper       — type-analysis-mutation probe (ADR 0020 rule 4):
#                     a DISPOSABLE evaluator copy whose type_of()
#                     evaluates (assign handler) must be DETECTED by
#                     the state/separation cases (F06-15/35/36 FAIL)
#
# Fails against 4c057a1 by design (leg O repro cases mismatch there;
# evidence preserved: build/qual-regression/f06-evidence/).
# Usage: regression-m9f06-condop.sh [F|O|T]
# Exit: 0 = expectations met, 1 = regression violated, 2 = usage,
#       3 = environment unavailable (base SHA / git / corpus missing).
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
DRIVER="$QUAL/regression-m9f06-condop-driver.py"
CORPUS600="$QUAL/corpus600.json"
BASE_SHA=4c057a1
ONLY="${1:-ALL}"

[ -f "$DRIVER" ] && [ -f "$CORPUS600" ] || {
    echo "REG-M9F06: UNAVAILABLE (driver or corpus600 missing)" >&2
    exit 3; }
command -v git >/dev/null 2>&1 || {
    echo "REG-M9F06: UNAVAILABLE (git required for the base leg)" >&2
    exit 3; }
git -C "$ROOT" cat-file -e "${BASE_SHA}^{commit}" 2>/dev/null || {
    echo "REG-M9F06: UNAVAILABLE (base SHA $BASE_SHA not in history)" \
        >&2
    exit 3; }

W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f06"
mkdir -p "$W" || exit 2
PASSN=0; FAILN=0

res() { # res <name> <expect-rc> <actual-rc>
    if [ "$2" = "$3" ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: %s (rc=%s)\n' "$1" "$3"
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s (rc=%s expected %s)\n' "$1" "$3" "$2"
    fi
}

note_count() { grep -c '^NOTE' "$1" 2>/dev/null || true; }

# run_driver <evaluator-dir> <outfile> [extra driver args...]
run_driver() {
    d="$1"; out="$2"; shift 2
    python3 "$DRIVER" --evaluator-dir "$d" --corpus600 "$CORPUS600" "$@" \
        > "$W/$out" 2> "$W/$out.err"
    printf '%s' "$?"
}

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "F" ]; then
    rc=$(run_driver "$QUAL" leg-fixed.json)
    res "F fixed tree: driver rc=0" 0 "$rc"
    python3 - "$W/leg-fixed.json" <<'PYEOF'
import json, sys
cases = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
bad = [c["case"]["id"] for c in cases if c["case"]["verdict"] != "PASS"]
print("LEG-F: %d cases executed, failures: %s" % (len(cases), bad or "none"),
      file=sys.stderr)
sys.exit(1 if bad else 0)
PYEOF
    res "F fixed tree: every case verdict PASS (38 cases)" 0 $?
    nc=$(note_count "$W/leg-fixed.json.err")
    if [ "$nc" = "0" ]; then
        PASSN=$((PASSN + 1))
        printf 'PASS: F fixed tree: no NOTEs (type_of present)\n'
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: F fixed tree: unexpected NOTEs (%s)\n' "$nc"
    fi
fi

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "O" ]; then
    mkdir -p "$W/eval-base" || exit 2
    git -C "$ROOT" show "${BASE_SHA}:tests/qual/evaluator.py" \
        > "$W/eval-base/evaluator.py" || {
        echo "REG-M9F06: UNAVAILABLE (cannot extract base evaluator)" \
            >&2
        exit 3; }
    rc=$(run_driver "$W/eval-base" leg-base.json)
    # At the base the repro cases MUST mismatch -> driver rc=1.
    res "O base $BASE_SHA: driver rc=1 (repro cases mismatch)" 1 "$rc"
    nc=$(note_count "$W/leg-base.json.err")
    if [ "$nc" = "3" ]; then
        PASSN=$((PASSN + 1))
        printf 'PASS: O base: 3 newcap NOTEs (type_of API absent — new capability, not reproducers)\n'
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: O base: expected 3 newcap NOTEs, got %s\n' "$nc"
    fi
    python3 - "$W/leg-base.json" <<'PYEOF'
import json, sys
cases = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
repro = [c["case"] for c in cases if c["case"]["cls"] == "repro"]
boundary = [c["case"] for c in cases if c["case"]["cls"] == "boundary"]
bad = []
if len(repro) != 16:
    bad.append("repro count %d != 16" % len(repro))
if len(boundary) != 19:
    bad.append("boundary count %d != 19" % len(boundary))
for c in repro:
    if c["verdict"] != "FAIL":
        bad.append("%s: repro case PASSED at base — NOT a discriminating "
                   "reproducer" % c["id"])
for c in boundary:
    if c["verdict"] != "PASS":
        bad.append("%s: boundary case FAILED at base — fix changed "
                   "non-defect behaviour" % c["id"])
for b in bad:
    print("LEG-O-FAIL: %s" % b, file=sys.stderr)
sys.exit(1 if bad else 0)
PYEOF
    res "O base: 16 repro mismatch + 19 boundary preserve" 0 $?
fi

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "T" ]; then
    # ADR 0020 rule 4 — mutation probe on a DISPOSABLE copy (the real
    # evaluator and permanent evidence are NEVER mutated): make
    # type_of() EVALUATE (assign handler) -> type analysis mutates env
    # and produces side effects. The state/separation cases must
    # DETECT it (F06-15/35/36 must FAIL).
    mkdir -p "$W/eval-tamper" || exit 2
    cp "$QUAL/evaluator.py" "$W/eval-tamper/evaluator.py" || exit 2
    python3 - "$W/eval-tamper/evaluator.py" <<'PYEOF'
import sys
p = sys.argv[1]
src = open(p).read()
anchor = ('        if e[1] not in env["statics"]:\n'
          '            raise Reject("type analysis: unknown static %r" '
          '% e[1])\n'
          '        return promote(ty(env["statics"][e[1]]["type"]))')
assert src.count(anchor) == 1, "tamper anchor not found exactly once"
mutant = anchor.replace(
    '        return promote(ty(env["statics"][e[1]]["type"]))',
    '        eval_expr(["assign", e[1], e[2]], env)  # TAMPER PROBE\n'
    '        return promote(ty(env["statics"][e[1]]["type"]))')
open(p, "w").write(src.replace(anchor, mutant))
PYEOF
    if [ $? != 0 ]; then
        echo "REG-M9F06: UNAVAILABLE (tamper injection failed)" >&2
        exit 3
    fi
    rc=$(run_driver "$W/eval-tamper" leg-tamper.json \
        --only F06-15,F06-35,F06-36)
    res "T tamper: driver rc=1 (mutation detected)" 1 "$rc"
    python3 - "$W/leg-tamper.json" <<'PYEOF'
import json, sys
cases = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
bad = []
if len(cases) != 3:
    bad.append("expected 3 tamper-probe cases, got %d" % len(cases))
for c in cases:
    cid = c["case"]["id"]
    if c["case"]["verdict"] != "FAIL":
        bad.append("%s: TAMPER SURVIVED (verdict %s)"
                   % (cid, c["case"]["verdict"]))
for b in bad:
    print("LEG-T-FAIL: %s" % b, file=sys.stderr)
sys.exit(1 if bad else 0)
PYEOF
    res "T tamper: F06-15/35/36 all detect the type-analysis mutation" 0 $?
fi

echo "REG-M9F06-CONDOP: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0
