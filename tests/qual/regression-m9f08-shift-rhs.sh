#!/bin/sh
# REG-M9F08-SHIFT-RHS — M9-F08 regression (LOW/MEDIUM, M9 corrective
# follow-up to PR-A; ADR 0020 test-first defect correction):
# the evaluator bin branch evaluated a shift's RIGHT operand TWICE (once
# for type/value, once for the shift count). C99 6.5.7 evaluates the RHS
# EXACTLY ONCE, so an impure RHS fired its side effects twice and the
# second read could see a mutated env (wrong count). PRE-EXISTING —
# present at 46b288c and earlier (4c057a1 verified), NOT an F06
# regression. No corpus frame impact (no corpus case exercises an impure
# shift RHS — frames byte-identical base vs fix, all three corpora).
#
# Independent expected results (repro probes P1-P3 hand-derived from
# C99 + the target model; build/qual-regression/f08-evidence/):
#   P1 1 << (ia+=1, 2)   C: ia==1 once, value 4   at base: ia=2
#   P2 1 << (ia+=1, ia)  C: ia==1, count 1, 2     at base: ia=2, 4
#   P3 2 << bump()       C: cnt==1, value 4       at base: cnt=2, 8
#
# Fix (evaluator v2.2 -> v2.3): the line-771 evaluation already yields
# rt/rv — use rv for the shift value, rt for the promotion; the
# redundant RHS re-evaluation is REMOVED. Pure-RHS type/value unchanged.
#
# Legs (accounted SEPARATELY — repeated legs are not new coverage):
#   F  fixed tree   — ALL 23 cases must PASS (type+value+state checks)
#   O  base 46b288c — discriminating power: the 6 `repro` cases MUST
#                     mismatch there; the 17 `boundary` cases MUST still
#                     PASS (behaviour the fix must not change)
#   T  tamper       — mutation probe (ADR 0020 rule 4): a DISPOSABLE
#                     copy with the double-evaluation RE-INJECTED must be
#                     DETECTED (all 6 repro cases FAIL; boundary pure
#                     cases unaffected by the injection)
#
# Fails against 46b288c by design (leg O repro cases mismatch there;
# evidence preserved: build/qual-regression/f08-evidence/).
# Usage: regression-m9f08-shift-rhs.sh [F|O|T]
# Exit: 0 = expectations met, 1 = regression violated, 2 = usage,
#       3 = environment unavailable (base SHA / git / corpus missing).
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
DRIVER="$QUAL/regression-m9f08-shift-rhs-driver.py"
BASE_SHA=46b288c
REPRO_IDS="F08-R1,F08-R2,F08-R3,F08-R4,F08-R5,F08-R6"
ONLY="${1:-ALL}"

[ -f "$DRIVER" ] || {
    echo "REG-M9F08: UNAVAILABLE (driver missing)" >&2
    exit 3; }
command -v git >/dev/null 2>&1 || {
    echo "REG-M9F08: UNAVAILABLE (git required for the base leg)" >&2
    exit 3; }
git -C "$ROOT" cat-file -e "${BASE_SHA}^{commit}" 2>/dev/null || {
    echo "REG-M9F08: UNAVAILABLE (base SHA $BASE_SHA not in history)" \
        >&2
    exit 3; }

W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f08"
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

# run_driver <evaluator-dir> <outfile> [extra driver args...]
run_driver() {
    d="$1"; out="$2"; shift 2
    python3 "$DRIVER" --evaluator-dir "$d" "$@" \
        > "$W/$out" 2> "$W/$out.err"
    printf '%s' "$?"
}

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "F" ]; then
    rc=$(run_driver "$QUAL" leg-fixed.json)
    res "F fixed tree: driver rc=0" 0 "$rc"
    python3 - "$W/leg-fixed.json" <<'PYEOF'
import json, sys
cases = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
bad = [c["id"] for c in cases if c["verdict"] != "PASS"]
print("LEG-F: %d cases executed, failures: %s" % (len(cases), bad or "none"),
      file=sys.stderr)
if len(cases) != 23:
    print("LEG-F-FAIL: expected 23 cases, got %d" % len(cases),
          file=sys.stderr)
    sys.exit(1)
sys.exit(1 if bad else 0)
PYEOF
    res "F fixed tree: every case verdict PASS (23 cases)" 0 $?
fi

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "O" ]; then
    mkdir -p "$W/eval-base" || exit 2
    git -C "$ROOT" show "${BASE_SHA}:tests/qual/evaluator.py" \
        > "$W/eval-base/evaluator.py" || {
        echo "REG-M9F08: UNAVAILABLE (cannot extract base evaluator)" \
            >&2
        exit 3; }
    rc=$(run_driver "$W/eval-base" leg-base.json)
    # At the base the repro cases MUST mismatch -> driver rc=1.
    res "O base $BASE_SHA: driver rc=1 (repro cases mismatch)" 1 "$rc"
    python3 - "$W/leg-base.json" <<'PYEOF'
import json, sys
cases = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
repro = [c for c in cases if c["cls"] == "repro"]
boundary = [c for c in cases if c["cls"] == "boundary"]
bad = []
if len(repro) != 6:
    bad.append("repro count %d != 6" % len(repro))
if len(boundary) != 17:
    bad.append("boundary count %d != 17" % len(boundary))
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
    res "O base: 6 repro mismatch + 17 boundary preserve" 0 $?
fi

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "T" ]; then
    # ADR 0020 rule 4 — mutation probe on a DISPOSABLE copy (the real
    # evaluator is NEVER mutated): RE-INJECT the double evaluation ->
    # the 6 repro cases must FAIL (detected); specificity: the injection
    # must not change pure-RHS behaviour (17 boundary cases stay green
    # under the tampered tree).
    mkdir -p "$W/eval-tamper" || exit 2
    cp "$QUAL/evaluator.py" "$W/eval-tamper/evaluator.py" || exit 2
    python3 - "$W/eval-tamper/evaluator.py" <<'PYEOF'
import sys
p = sys.argv[1]
src = open(p).read()
anchor = '            r, _ = _shift(op, lv, rv, promote(lt), promote(rt))'
assert src.count(anchor) == 1, "tamper anchor not found exactly once"
mutant = ('            _, b = eval_expr(e[3], env)  # TAMPER PROBE\n'
          '            r, _ = _shift(op, lv, b, promote(lt), promote(rt))')
open(p, "w").write(src.replace(anchor, mutant))
PYEOF
    if [ $? != 0 ]; then
        echo "REG-M9F08: UNAVAILABLE (tamper injection failed)" >&2
        exit 3
    fi
    rc=$(run_driver "$W/eval-tamper" leg-tamper.json --only "$REPRO_IDS")
    res "T tamper: driver rc=1 (double-eval re-injection detected)" 1 "$rc"
    python3 - "$W/leg-tamper.json" <<'PYEOF'
import json, sys
cases = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
bad = []
if len(cases) != 6:
    bad.append("expected 6 tamper-probe cases, got %d" % len(cases))
for c in cases:
    if c["verdict"] != "FAIL":
        bad.append("%s: TAMPER SURVIVED (verdict %s)"
                   % (c["id"], c["verdict"]))
for b in bad:
    print("LEG-T-FAIL: %s" % b, file=sys.stderr)
sys.exit(1 if bad else 0)
PYEOF
    res "T tamper: all 6 repro cases detect the re-injected double-eval" \
        0 $?
    # Specificity: the injection must not change PURE-RHS behaviour —
    # all 17 boundary cases stay green under the tampered tree.
    BIDS="F08-B1,F08-B2,F08-B3,F08-B4,F08-B5,F08-B6,F08-B7,F08-B8,F08-B9,"
    BIDS="$BIDS F08-B10,F08-B11,F08-B12,F08-B13,F08-B14,F08-B15,F08-B16,F08-B17"
    rc=$(run_driver "$W/eval-tamper" leg-tamper-b.json --only "$BIDS")
    res "T tamper: driver rc=0 (17 pure-RHS boundary cases unaffected)" 0 "$rc"
fi

echo "REG-M9F08-SHIFT-RHS: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0